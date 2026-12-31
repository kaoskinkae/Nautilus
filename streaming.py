"""Bounded read-ahead for direct HTTP range transfers."""
from queue import Queue, Full
from threading import Event, Thread, BoundedSemaphore
from time import monotonic

CHUNK = 256 * 1024
SLOTS = 64
pool = BoundedSemaphore(4)


def transfer(stream, length, write, report):
    # Independent requests may seek to unrelated offsets. Never share a cursor.
    if length <= CHUNK or not pool.acquire(False):
        while length:
            block = stream.read(min(CHUNK, length))
            if not block:
                break
            write(block)
            length -= len(block)
        return
    queue = Queue(SLOTS)
    cancel = Event()

    def put(item):
        while not cancel.is_set():
            try:
                queue.put(item, timeout=.1)
                return
            except Full:
                continue

    def fill():
        left = length
        try:
            while left and not cancel.is_set():
                block = stream.read(min(CHUNK, left))
                if not block:
                    break
                put(block)
                left -= len(block)
        except OSError as error:
            put(error)
        finally:
            put(None)

    reader = Thread(target=fill, daemon=True)
    try:
        reader.start()
        next_report = 0
        while True:
            block = queue.get()
            if block is None:
                break
            if isinstance(block, Exception):
                raise block
            if monotonic() >= next_report:
                report(round(100 * queue.qsize() / SLOTS))
                next_report = monotonic() + .25
            write(block)
    finally:
        cancel.set()
        reader.join()
        pool.release()
