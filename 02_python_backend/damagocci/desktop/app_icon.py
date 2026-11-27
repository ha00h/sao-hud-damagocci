import os
import sys

from damagocci import config

APP_NAME = "Damagocci"
ICON_PNG = os.path.join(config.BASE_DIR, "assets", "app_icon.png")
ICON_ICO = os.path.join(config.BASE_DIR, "assets", "app_icon.ico")


def set_app_icon():
    """프로세스 시작 시 메인 스레드에서 호출. OpenCV 창보다 먼저 호출해야 한다."""
    try:
        if sys.platform == "darwin":
            _set_mac_icon()
        elif os.name == "nt":
            _set_windows_app_id()
    except Exception as e:
        print(f"⚠️ 앱 아이콘 설정 실패: {e}")


def apply_window_icon(window_title: str):
    """Windows 전용: cv2.namedWindow 로 만든 창에 아이콘을 붙인다."""
    if os.name != "nt":
        return
    try:
        import ctypes

        user32 = ctypes.windll.user32
        hwnd = user32.FindWindowW(None, window_title)
        if not hwnd:
            return
        IMAGE_ICON, LR_LOADFROMFILE, WM_SETICON = 1, 0x10, 0x80
        for which, size in ((0, 16), (1, 32)):  # ICON_SMALL, ICON_BIG
            hicon = user32.LoadImageW(None, ICON_ICO, IMAGE_ICON, size, size, LR_LOADFROMFILE)
            if hicon:
                user32.SendMessageW(hwnd, WM_SETICON, which, hicon)
    except Exception as e:
        print(f"⚠️ 창 아이콘 설정 실패: {e}")


def _set_mac_icon():
    from AppKit import NSApplication, NSImage
    from Foundation import NSBundle

    info = NSBundle.mainBundle().infoDictionary()
    if info is not None:
        info["CFBundleName"] = APP_NAME

    image = NSImage.alloc().initWithContentsOfFile_(ICON_PNG)
    if image is not None:
        NSApplication.sharedApplication().setApplicationIconImage_(image)


def _set_windows_app_id():
    import ctypes

    # python.exe 와 작업 표시줄 그룹을 분리해야 창 아이콘이 작업 표시줄에도 보인다.
    ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID(f"{APP_NAME}.Backend")
