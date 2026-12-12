/* Regression probe for the Layers panel popup near a work-area edge.
 * Build with x86_64-w64-mingw32-gcc popup-exclusion.c -o popup-exclusion.exe -luser32
 * Run with photoshop-cl run /absolute/path/to/popup-exclusion.exe. */
#include <windows.h>
#include <stdio.h>

static HMENU menu;
static TPMPARAMS params = { sizeof(TPMPARAMS) };
static int passed;

static LRESULT CALLBACK owner_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_ENTERIDLE && wp == MSGF_MENU)
    {
        RECT item, overlap;
        int i;
        for (i = 0; i < 3; ++i)
            if (!GetMenuItemRect(NULL, menu, i, &item) ||
                IntersectRect(&overlap, &item, &params.rcExclude)) break;
        passed = i == 3;
        EndMenu();
        return 0;
    }
    if (msg == WM_TIMER)
    {
        EndMenu();
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int main(void)
{
    WNDCLASSW cls = { .lpfnWndProc = owner_proc, .lpszClassName = L"PopupProbe" };
    RECT work;
    HWND hwnd;

    cls.hInstance = GetModuleHandleW(NULL);
    if (!RegisterClassW(&cls) || !SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0)) return 2;
    hwnd = CreateWindowW(cls.lpszClassName, L"", WS_POPUP, 0, 0, 1, 1, NULL, NULL, cls.hInstance, NULL);
    menu = CreatePopupMenu();
    if (!hwnd || !menu || !SetTimer(hwnd, 1, 2000, NULL)) return 2;
    AppendMenuW(menu, MF_STRING, 1, L"Solid Color...");
    AppendMenuW(menu, MF_STRING, 2, L"Gradient...");
    AppendMenuW(menu, MF_STRING, 3, L"Pattern...");
    SetRect(&params.rcExclude, work.right - 51, work.bottom - 16, work.right - 49, work.bottom - 14);
    TrackPopupMenuEx(menu, TPM_VERTICAL | TPM_RETURNCMD, work.right - 65, work.bottom - 2, hwnd, &params);
    DestroyMenu(menu);
    DestroyWindow(hwnd);
    puts(passed ? "PASS" : "FAIL");
    return !passed;
}
