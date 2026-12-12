/* Start Wine and printer discovery while the launcher syncs assets. Wine's
 * winspool shares its initialization mutex across processes in the prefix. */
#include <windows.h>

DWORD WINAPI start(void)
{
    /* Keep the mutex alive briefly for Photoshop even with no printers.
     * This process runs independently. A late launch simply enumerates again. */
    if (!LoadLibraryExW(L"winspool.drv", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32)) return 1;
    Sleep(2000);
    return 0;
}
