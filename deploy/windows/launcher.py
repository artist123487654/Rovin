"""Windows desktop entry for the embedded Python runtime."""
import ctypes
from ctypes import wintypes
import os
from pathlib import Path
import sys
import threading

root = Path(__file__).resolve().parent
os.chdir(root)
os.environ['ROVIN_INSTALLED'] = '1'
sys.executable = str(root / 'python' / 'python.exe')
sys.dont_write_bytecode = True
for name in list(os.environ):
    if name.startswith('YOURRADAR_'):
        del os.environ[name]
kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateEventW.restype = wintypes.HANDLE
kernel.OpenEventW.restype = wintypes.HANDLE
event_name = r'Local\Rovin.Beta.Stop'
def notice(message):
    ctypes.windll.user32.MessageBoxW(None, message, 'Rovin', 0x40)

def main():
    if '--stop' in sys.argv:
        handle = kernel.OpenEventW(2, False, event_name)
        if handle:
            kernel.SetEvent(wintypes.HANDLE(handle))
        return
    import rovin
    import server.host as host
    port = 18787
    if host.desktop_event(port):
        return
    handle = kernel.CreateEventW(None, True, False, event_name)
    if not handle:
        raise ctypes.WinError()
    original = host.server
    def server(*args, **kwargs):
        http = original(*args, **kwargs)
        def watch():
            if kernel.WaitForSingleObject(wintypes.HANDLE(handle), 0xffffffff) == 0:
                http.shutdown()
        threading.Thread(target=watch, daemon=True).start()
        return http
    host.server = server
    rovin.main(['start', '--desktop', '--port', str(port)])

try:
    main()
except Exception as exc:
    chinese = (kernel.GetUserDefaultUILanguage() & 0x3ff) == 4
    notice(('Rovin 启动失败' if chinese else 'Rovin could not start') + '\n' + str(exc))
    raise
