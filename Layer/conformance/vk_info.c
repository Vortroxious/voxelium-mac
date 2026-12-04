// Prints what the Vulkan driver offers that matters for Zink's GL version:
// Mesa needs geometry shaders for GL 3.2 and transform feedback for GL 3.0.
// Loads a bare Mesa ICD (vk_icdGetInstanceProcAddr) or a loader/MoltenVK
// (vkGetInstanceProcAddr).
#include "conformance.h"
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <vulkan/vulkan.h>

int vx_vulkan_info(const char *driver_path) {
    void *lib = dlopen(driver_path, RTLD_NOW | RTLD_LOCAL);
    if (!lib) { printf("VULKAN_FAIL dlopen %s: %s\n", driver_path, dlerror()); return 1; }
    PFN_vkGetInstanceProcAddr gipa = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
    if (!gipa) gipa = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vk_icdGetInstanceProcAddr");
    if (!gipa) { printf("VULKAN_FAIL no GetInstanceProcAddr in %s\n", driver_path); return 1; }

    PFN_vkCreateInstance CreateInstance = (PFN_vkCreateInstance)gipa(NULL, "vkCreateInstance");
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .pApplicationName = "vxgl-conformance",
                             .apiVersion = VK_API_VERSION_1_3};
    // MoltenVK is a portability driver and is only listed with this flag; a
    // conformant ICD (KosmicKrisp) rejects unknown extensions, so try both.
    const char *port_ext[] = {"VK_KHR_portability_enumeration"};
    VkInstanceCreateInfo ici = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app};
    VkInstance inst = NULL;
    VkResult r = CreateInstance(&ici, NULL, &inst);
    if (r != VK_SUCCESS) {
        ici.flags = VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR;
        ici.enabledExtensionCount = 1;
        ici.ppEnabledExtensionNames = port_ext;
        r = CreateInstance(&ici, NULL, &inst);
    }
    if (r != VK_SUCCESS) { printf("VULKAN_FAIL vkCreateInstance %d\n", r); return 1; }

    PFN_vkEnumeratePhysicalDevices Enum = (PFN_vkEnumeratePhysicalDevices)gipa(inst, "vkEnumeratePhysicalDevices");
    PFN_vkGetPhysicalDeviceProperties2 Props2 = (PFN_vkGetPhysicalDeviceProperties2)gipa(inst, "vkGetPhysicalDeviceProperties2");
    PFN_vkGetPhysicalDeviceFeatures2 Feats2 = (PFN_vkGetPhysicalDeviceFeatures2)gipa(inst, "vkGetPhysicalDeviceFeatures2");
    PFN_vkEnumerateDeviceExtensionProperties DevExts =
        (PFN_vkEnumerateDeviceExtensionProperties)gipa(inst, "vkEnumerateDeviceExtensionProperties");
    uint32_t n = 1;
    VkPhysicalDevice pd = NULL;
    Enum(inst, &n, &pd);
    if (!n || !pd) { printf("VULKAN_FAIL no physical device\n"); return 1; }

    VkPhysicalDeviceDriverProperties drv = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES};
    VkPhysicalDeviceProperties2 p2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &drv};
    Props2(pd, &p2);
    VkPhysicalDeviceTransformFeedbackFeaturesEXT xfb = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_FEATURES_EXT};
    VkPhysicalDeviceRobustness2FeaturesEXT rb2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ROBUSTNESS_2_FEATURES_EXT, .pNext = &xfb};
    VkPhysicalDeviceFeatures2 f2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &rb2};
    Feats2(pd, &f2);
    uint32_t next = 0;
    DevExts(pd, NULL, &next, NULL);
    VkExtensionProperties exts[512];
    if (next > 512) next = 512;
    DevExts(pd, NULL, &next, exts);
    int has_xfb_ext = 0, has_custom_border = 0;
    for (uint32_t i = 0; i < next; i++) {
        if (!strcmp(exts[i].extensionName, VK_EXT_TRANSFORM_FEEDBACK_EXTENSION_NAME)) has_xfb_ext = 1;
        if (!strcmp(exts[i].extensionName, "VK_EXT_custom_border_color")) has_custom_border = 1;
    }
    uint32_t v = p2.properties.apiVersion;
    printf("vulkan device: %s, Vulkan %u.%u.%u, driver %s (%s), %u device extensions\n", p2.properties.deviceName,
           VK_API_VERSION_MAJOR(v), VK_API_VERSION_MINOR(v), VK_API_VERSION_PATCH(v), drv.driverName, drv.driverInfo, next);
    printf("  geometryShader=%u tessellationShader=%u shaderFloat64=%u\n", f2.features.geometryShader,
           f2.features.tessellationShader, f2.features.shaderFloat64);
    printf("  VK_EXT_transform_feedback=%s transformFeedback=%u geometryStreams=%u\n", has_xfb_ext ? "yes" : "no",
           xfb.transformFeedback, xfb.geometryStreams);
    printf("  VK_EXT_custom_border_color=%s\n", has_custom_border ? "yes" : "no");
    // Zink requires nullDescriptor (robustness2).
    printf("  robustness2: robustBufferAccess2=%u robustImageAccess2=%u nullDescriptor=%u\n",
           rb2.robustBufferAccess2, rb2.robustImageAccess2, rb2.nullDescriptor);
    printf("  maxComputeSharedMemorySize=%u\n", p2.properties.limits.maxComputeSharedMemorySize);
    const VkPhysicalDeviceLimits *lim = &p2.properties.limits;
    printf("  per stage: samplers=%u sampledImages=%u storageImages=%u uniformBuffers=%u storageBuffers=%u resources=%u\n",
           lim->maxPerStageDescriptorSamplers, lim->maxPerStageDescriptorSampledImages, lim->maxPerStageDescriptorStorageImages,
           lim->maxPerStageDescriptorUniformBuffers, lim->maxPerStageDescriptorStorageBuffers, lim->maxPerStageResources);
    printf("  per set: samplers=%u sampledImages=%u\n", lim->maxDescriptorSetSamplers, lim->maxDescriptorSetSampledImages);
    PFN_vkDestroyInstance Destroy = (PFN_vkDestroyInstance)gipa(inst, "vkDestroyInstance");
    Destroy(inst, NULL);
    printf("VULKAN_INFO_OK\n");
    return 0;
}
