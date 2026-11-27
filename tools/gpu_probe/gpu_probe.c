/* Comprehensive GPU, DirectML/Sensei, CUDA, NVAPI, DXCore, OpenCL, and heap-cache
 * verification probe for linux-photoshop-cl. */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <stdio.h>
#include <d3d12.h>
#include <dxgi1_4.h>

#define D3D_FL_1_0_CORE 0x1000

int main(void)
{
    int failures = 0;

    /* 1. D3D12 1_0_CORE (DirectML / Adobe Sensei shim test) */
    HMODULE d3d12 = LoadLibraryA("d3d12.dll");
    if (d3d12) {
        HRESULT (WINAPI *create)(IUnknown *, UINT, REFIID, void **) =
            (void *)GetProcAddress(d3d12, "D3D12CreateDevice");
        ID3D12Device *dev = NULL;
        HRESULT hr = create ? create(NULL, D3D_FL_1_0_CORE, &IID_ID3D12Device, (void **)&dev) : E_FAIL;
        printf("D3D12_1_0_CORE (DirectML/Sensei shim): %s (hr=0x%08lx)\n",
               SUCCEEDED(hr) ? "PASS" : "FAIL", (unsigned long)hr);
        if (dev) ID3D12Device_Release(dev);
        else failures++;
    } else {
        printf("D3D12_1_0_CORE: FAIL (LoadLibrary d3d12.dll failed)\n");
        failures++;
    }

    /* 2. DXGI adapter enumeration (DXVK 3.1.1) */
    HMODULE dxgi = LoadLibraryA("dxgi.dll");
    if (dxgi) {
        HRESULT (WINAPI *cf)(REFIID, void **) = (void *)GetProcAddress(dxgi, "CreateDXGIFactory1");
        IDXGIFactory1 *fac = NULL;
        if (cf && SUCCEEDED(cf(&IID_IDXGIFactory1, (void **)&fac))) {
            IDXGIAdapter1 *ad = NULL;
            if (SUCCEEDED(IDXGIFactory1_EnumAdapters1(fac, 0, &ad))) {
                DXGI_ADAPTER_DESC1 desc;
                IDXGIAdapter1_GetDesc1(ad, &desc);
                printf("DXGI Adapter 0: %ls (VRAM=%llu MB)\n",
                       desc.Description,
                       (unsigned long long)(desc.DedicatedVideoMemory / (1024 * 1024)));
                IDXGIAdapter1_Release(ad);
            } else {
                printf("DXGI Adapter 0: FAIL (no adapter)\n");
                failures++;
            }
            IDXGIFactory1_Release(fac);
        } else {
            printf("DXGI Factory: FAIL\n");
            failures++;
        }
    } else {
        printf("DXGI: FAIL (LoadLibrary dxgi.dll failed)\n");
        failures++;
    }

    /* 3. CUDA (patched nvcuda.dll + D3D11 interop) */
    HMODULE nvcuda = LoadLibraryA("nvcuda.dll");
    if (nvcuda) {
        int (WINAPI *cuInit)(unsigned int) = (void *)GetProcAddress(nvcuda, "cuInit");
        int (WINAPI *cuDeviceGetCount)(int *) = (void *)GetProcAddress(nvcuda, "cuDeviceGetCount");
        int (WINAPI *cuDeviceGetName)(char *, int, int) = (void *)GetProcAddress(nvcuda, "cuDeviceGetName");
        void *d3d11reg = (void *)GetProcAddress(nvcuda, "cuGraphicsD3D11RegisterResource");
        int count = 0;
        char name[128] = {0};
        int r = cuInit ? cuInit(0) : -1;
        if (r == 0 && cuDeviceGetCount) cuDeviceGetCount(&count);
        if (count > 0 && cuDeviceGetName) cuDeviceGetName(name, sizeof(name), 0);
        printf("CUDA (nvcuda.dll): %s (count=%d, dev=\"%s\", D3D11Interop=%s)\n",
               (r == 0 && count > 0) ? "PASS" : "SKIP/UNAVAILABLE",
               count, name, d3d11reg ? "YES" : "NO");
    } else {
        printf("CUDA (nvcuda.dll): SKIP (non-NVIDIA host)\n");
    }

    /* 4. NVAPI */
    HMODULE nvapi = LoadLibraryA("nvapi64.dll");
    printf("NVAPI (nvapi64.dll): %s\n", nvapi ? "PASS" : "SKIP (non-NVIDIA host)");

    /* 5. DXCore (patched adapter attributes) */
    HMODULE dxcore = LoadLibraryA("dxcore.dll");
    printf("DXCore (dxcore.dll): %s (factory=%s)\n",
           dxcore ? "PASS" : "FAIL",
           (dxcore && GetProcAddress(dxcore, "DXCoreCreateAdapterFactory")) ? "YES" : "NO");
    if (!dxcore) failures++;

    /* 6. OpenCL (patched clCreateCommandQueueWithProperties + D3D11 sharing) */
    HMODULE ocl = LoadLibraryA("opencl.dll");
    printf("OpenCL (opencl.dll): %s (clCreateCommandQueueWithProperties=%s)\n",
           ocl ? "PASS" : "FAIL",
           (ocl && GetProcAddress(ocl, "clCreateCommandQueueWithProperties")) ? "YES" : "NO");

    /* 7. Large heap warm-page benchmark (400 x 4 MiB = 1.6 GiB) */
    LARGE_INTEGER freq, t0, t1;
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&t0);
    for (int i = 0; i < 400; i++) {
        char *p = HeapAlloc(GetProcessHeap(), 0, 4 * 1024 * 1024);
        if (p) {
            for (size_t o = 0; o < 4 * 1024 * 1024; o += 4096) p[o] = (char)i;
            HeapFree(GetProcessHeap(), 0, p);
        }
    }
    QueryPerformanceCounter(&t1);
    double ms = (double)(t1.QuadPart - t0.QuadPart) * 1000.0 / (double)freq.QuadPart;
    printf("Large-heap 400x4MB (1.6GB) alloc+touch+free: %.1f ms (%.2f GB/s)\n",
           ms, 1.6 / (ms / 1000.0));

    return failures ? 1 : 0;
}
