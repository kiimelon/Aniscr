#import <Foundation/Foundation.h>

#include <vulkan/vulkan.h>
#include <cstdio>
#include <cstring>
#include <vector>

static void print_version(const char *name, uint32_t v)
{
    printf("%s: %u.%u.%u\n", name,
           VK_API_VERSION_MAJOR(v),
           VK_API_VERSION_MINOR(v),
           VK_API_VERSION_PATCH(v));
}

static int test_vulkan()
{
    uint32_t version = VK_API_VERSION_1_0;

    if (vkEnumerateInstanceVersion(&version) != VK_SUCCESS)
        return 1;

    print_version("Vulkan runtime API", version);

    VkApplicationInfo app{};
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "Aniscr MoltenVK Test";
    app.apiVersion = VK_API_VERSION_1_2;

    uint32_t ext_count = 0;

    if (vkEnumerateInstanceExtensionProperties(
            nullptr, &ext_count, nullptr) != VK_SUCCESS)
        return 1;

    std::vector<VkExtensionProperties> extensions(ext_count);

    if (vkEnumerateInstanceExtensionProperties(
            nullptr, &ext_count, extensions.data()) != VK_SUCCESS)
        return 1;

    bool portability = false;

    for (const auto &ext : extensions) {
        if (strcmp(ext.extensionName,
                   VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME) == 0)
            portability = true;
    }

    const char *instance_exts[] = {
        VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME
    };

    VkInstanceCreateInfo info{};
    info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    info.pApplicationInfo = &app;

    if (portability) {
        info.flags = VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR;
        info.enabledExtensionCount = 1;
        info.ppEnabledExtensionNames = instance_exts;
    }

    VkInstance instance = VK_NULL_HANDLE;

    VkResult result = vkCreateInstance(&info, nullptr, &instance);

    if (result != VK_SUCCESS) {
        printf("vkCreateInstance: FAIL (%d)\n", result);
        return 1;
    }

    printf("Vulkan instance: PASS\n");

    uint32_t count = 0;

    result = vkEnumeratePhysicalDevices(instance, &count, nullptr);

    if (result != VK_SUCCESS || count == 0) {
        printf("Physical device enumeration: FAIL\n");
        return 1;
    }

    std::vector<VkPhysicalDevice> devices(count);

    if (vkEnumeratePhysicalDevices(
            instance, &count, devices.data()) != VK_SUCCESS)
        return 1;

    printf("Physical device count: %u\n", count);

    VkPhysicalDevice physical = devices[0];

    VkPhysicalDeviceProperties properties{};
    vkGetPhysicalDeviceProperties(physical, &properties);

    printf("GPU: %s\n", properties.deviceName);
    printf("Vendor ID: 0x%04x\n", properties.vendorID);

    print_version("GPU Vulkan API", properties.apiVersion);

    if (properties.vendorID != 0x106b) {
        printf("Apple GPU detection: FAIL\n");
        return 1;
    }

    printf("Apple GPU detection: PASS\n");

    uint32_t family_count = 0;

    vkGetPhysicalDeviceQueueFamilyProperties(
        physical, &family_count, nullptr);

    std::vector<VkQueueFamilyProperties> families(family_count);

    vkGetPhysicalDeviceQueueFamilyProperties(
        physical, &family_count, families.data());

    uint32_t family = UINT32_MAX;

    for (uint32_t i = 0; i < family_count; ++i) {
        if ((families[i].queueFlags & VK_QUEUE_GRAPHICS_BIT)
            && families[i].queueCount > 0) {
            family = i;
            break;
        }
    }

    if (family == UINT32_MAX) {
        printf("Graphics queue family: FAIL\n");
        return 1;
    }

    printf("Graphics queue family: PASS (%u)\n", family);

    float priority = 1.0f;

    VkDeviceQueueCreateInfo queue_info{};
    queue_info.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
    queue_info.queueFamilyIndex = family;
    queue_info.queueCount = 1;
    queue_info.pQueuePriorities = &priority;

    uint32_t device_ext_count = 0;

    if (vkEnumerateDeviceExtensionProperties(
            physical, nullptr,
            &device_ext_count, nullptr) != VK_SUCCESS)
        return 1;

    std::vector<VkExtensionProperties> device_exts(device_ext_count);

    if (vkEnumerateDeviceExtensionProperties(
            physical, nullptr,
            &device_ext_count, device_exts.data()) != VK_SUCCESS)
        return 1;

    const char *enabled_exts[] = {
        "VK_KHR_portability_subset"
    };

    bool subset = false;

    for (const auto &ext : device_exts) {
        if (strcmp(ext.extensionName, enabled_exts[0]) == 0)
            subset = true;
    }

    VkDeviceCreateInfo device_info{};
    device_info.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
    device_info.queueCreateInfoCount = 1;
    device_info.pQueueCreateInfos = &queue_info;
    device_info.enabledExtensionCount = subset ? 1 : 0;
    device_info.ppEnabledExtensionNames =
        subset ? enabled_exts : nullptr;

    VkDevice device = VK_NULL_HANDLE;

    result = vkCreateDevice(
        physical, &device_info, nullptr, &device);

    if (result != VK_SUCCESS) {
        printf("Logical device: FAIL (%d)\n", result);
        return 1;
    }

    printf("Logical device: PASS\n");

    VkQueue queue = VK_NULL_HANDLE;

    vkGetDeviceQueue(device, family, 0, &queue);

    bool ok = queue != VK_NULL_HANDLE;

    printf("GPU queue: %s\n", ok ? "PASS" : "FAIL");

    if (vkDeviceWaitIdle(device) != VK_SUCCESS)
        ok = false;

    vkDestroyDevice(device, nullptr);
    vkDestroyInstance(instance, nullptr);

    printf("===== RESULT: %s =====\n", ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}

int main()
{
    @autoreleasepool {
        return test_vulkan();
    }
}
