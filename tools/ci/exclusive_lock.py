import time

try:
    import fcntl
except ImportError:
    import msvcrt
    fcntl = None

RETRY_SECONDS = 0.2


def try_lock(lock_file):
    """Takes the lock without waiting and reports whether it was free."""
    if fcntl:
        try:
            fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return False
        return True
    lock_file.seek(0)
    try:
        msvcrt.locking(lock_file.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError:
        return False
    return True


def hold_exclusive_lock(path, waiting_message):
    """Returns the open file at `path`, locked until it is closed or the process ends."""
    lock_file = open(path, "w")
    if try_lock(lock_file):
        return lock_file
    print(waiting_message, flush=True)
    if fcntl:
        fcntl.flock(lock_file, fcntl.LOCK_EX)
        return lock_file
    while not try_lock(lock_file):
        time.sleep(RETRY_SECONDS)
    return lock_file
