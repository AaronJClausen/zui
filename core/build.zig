const std = @import("std");

/// Misuse that must fail to compile with zui's own message. The build
/// system matches the *end* of an error line, so each `expected_error` is a
/// complete message.
const compile_error_cases = [_]struct { name: []const u8, expected_error: []const u8 }{
    .{ .name = "state_slots_not_power_of_two", .expected_error = "zui: limits.state_slots must be a power of two, got 1000" },
    .{ .name = "string_cache_entries_not_power_of_two", .expected_error = "zui: limits.string_cache_entries must be a power of two, got 1000" },
    .{ .name = "font_id_not_integer", .expected_error = "zui: FontId must be an integer or enum type, got f32" },
    .{ .name = "color_not_a_zui_color", .expected_error = "zui: Color must be zui.Color or zui.ExtendedColor, got [4]u8" },
    .{ .name = "text_missing_measure", .expected_error = "zui: text_missing_measure.Text does not implement zui.Text: missing `zuiMeasure`" },
    .{ .name = "text_measure_wrong_signature", .expected_error = "zui: text_measure_wrong_signature.Text.zuiMeasure must be fn (*text_measure_wrong_signature.Text, []const u8, style.MeasureKey(u16)) [2]f32, found fn (*text_measure_wrong_signature.Text, []const u8, u16, f32) [2]f32" },
    .{ .name = "text_unknown_declaration", .expected_error = "zui: text_unknown_declaration.Text declares unknown `zui_threadsafe`" },
    .{ .name = "text_thread_safe_not_bool", .expected_error = "zui: text_thread_safe_not_bool.Text.zui_thread_safe must be a bool, found comptime_int" },
    .{ .name = "text_without_text_contract", .expected_error = "zui: text() needs Config.Text set to a text contract" },
    .{ .name = "image_without_image_handle", .expected_error = "zui: image() needs Config.ImageHandle set to your image type" },
    .{ .name = "ids_repeated_name", .expected_error = "zui.ids: \"save\" appears more than once" },
    .{ .name = "semantics_without_feature", .expected_error = "zui: semantics() needs Config.features.semantics = true" },
    .{ .name = "chrome_regions_without_feature", .expected_error = "zui: chromeRegions() needs Config.features.chrome_regions = true" },
    .{ .name = "manipulation_without_gestures", .expected_error = "zui: manipulation() needs Config.features.gestures = true" },
    .{ .name = "double_tapped_without_gestures", .expected_error = "zui: doubleTapped() needs Config.features.gestures = true" },
    .{ .name = "pointer_events_without_gestures", .expected_error = "zui: pointerEvents() needs Config.features.gestures = true" },
    .{ .name = "dropped_without_gestures", .expected_error = "zui: dropped() needs Config.features.gestures = true" },
    .{ .name = "drag_payload_too_large", .expected_error = "zui: state type drag_payload_too_large.Document is 72 bytes, but a state slot holds at most 64; store an index into your own storage instead" },
    .{ .name = "wrap_without_feature", .expected_error = "zui: wrapChildren() needs Config.features.flex_wrap = true" },
    .{ .name = "nested_corners_without_feature", .expected_error = "/?/zui: Decoration.nested_corners needs Config.features.nested_corners = true' does not support struct initialization syntax" },
    .{ .name = "custom_without_custom_data", .expected_error = "zui: custom() needs Config.CustomData set to your payload type" },
    .{ .name = "path_without_max_path_points", .expected_error = "zui: path() needs Config.limits.max_path_points above 0" },
    .{ .name = "begin_path_without_max_path_points", .expected_error = "zui: beginPath() needs Config.limits.max_path_points above 0" },
    .{ .name = "stroke_widths_without_trails", .expected_error = "/?/zui: Stroke.widths needs Config.features.trails = true', found pointer" },
    .{ .name = "stroke_colors_without_trails", .expected_error = "/?/zui: Stroke.colors needs Config.features.trails = true', found pointer" },
    .{ .name = "dashes_of_too_many", .expected_error = "zui: a dash pattern has at most 8 lengths, got 9" },
    .{ .name = "curves_nurbs_degree_four", .expected_error = "zui_curves: a NURBS curve's degree is 1, 2 or 3, got 4" },
    .{ .name = "curves_nurbs_degree_zero", .expected_error = "zui_curves: a NURBS curve's degree is 1, 2 or 3, got 0" },
    .{ .name = "state_type_too_large", .expected_error = "zui: state type state_type_too_large.History is 80 bytes, but a state slot holds at most 64; store an index into your own storage instead" },
    .{ .name = "config_material_without_handle", .expected_error = "zui: commands includes .material but MaterialHandle is void" },
    .{ .name = "config_corner_shapes_without_round", .expected_error = "zui: corner_shapes does not include .round, which every other shape is drawn as" },
    .{ .name = "renderer_missing_submit", .expected_error = "zui: renderer_missing_submit.Renderer does not implement zui.Renderer: missing `zuiSubmit`" },
    .{ .name = "renderer_submit_wrong_signature", .expected_error = "zui: renderer_submit_wrong_signature.Renderer.zuiSubmit must be fn (*renderer_submit_wrong_signature.Renderer, zui.Surface, frame: anytype) !void" },
    .{ .name = "renderer_unknown_declaration", .expected_error = "zui: renderer_unknown_declaration.Renderer declares unknown `zui_command`" },
    .{ .name = "renderer_without_surfaces", .expected_error = "zui: renderer_without_surfaces.Renderer.zui_surfaces names no surface kind, so no host can give it one" },
    .{ .name = "renderer_material_without_handle", .expected_error = "zui: renderer_material_without_handle.Renderer.zui_commands includes .material but renderer_material_without_handle.Renderer.MaterialHandle is void" },
    .{ .name = "renderer_corner_shapes_without_round", .expected_error = "zui: renderer_corner_shapes_without_round.Renderer.zui_corner_shapes does not include .round, which every other shape is drawn as" },
    .{ .name = "renderer_output_formats_without_sdr", .expected_error = "zui: renderer_output_formats_without_sdr.Renderer.zui_output_formats does not include .sdr, which every window falls back to" },
    .{ .name = "renderer_hdr_output_without_extended_color", .expected_error = "zui: renderer_hdr_output_without_extended_color.Renderer.zui_output_formats includes .scrgb_fp16 but renderer_hdr_output_without_extended_color.Renderer.zui_extended_color is not true, so it would be given only clamped colors" },
    .{ .name = "renderer_render_thread_not_bool", .expected_error = "zui: renderer_render_thread_not_bool.Renderer.zui_render_thread must be a bool, found comptime_int" },
    .{ .name = "renderer_commands_wrong_type", .expected_error = "zui: renderer_commands_wrong_type.Renderer.zui_commands must be a zui.CommandSet, found struct { comptime @EnumLiteral() = .gradient, comptime @EnumLiteral() = .shadow }" },
    .{ .name = "gpu_not_a_struct", .expected_error = "zui: a GPU backend must be a struct type, got u8" },
    .{ .name = "sides_of_none", .expected_error = "zui: Sides.of() needs at least one side" },
    .{ .name = "sides_repeated", .expected_error = "zui: Sides.of() takes each side once, got .below twice" },
    .{ .name = "gpu_not_given_vocabulary", .expected_error = "zui: checkGpu takes the GPU contract's vocabulary, zui_gpu, as its second argument, got u8" },
    .{ .name = "gpu_missing_start", .expected_error = "zui: gpu_missing_start.Backend does not implement zui.Gpu: missing `zuiStart`" },
    .{ .name = "gpu_start_wrong_signature", .expected_error = "zui: gpu_start_wrong_signature.Backend.zuiStart must be fn (*gpu_start_wrong_signature.Backend, std.mem.Allocator, *const zui_gpu.StartOptions) zui_gpu.StartError!void, found fn (*gpu_start_wrong_signature.Backend) void" },
    .{ .name = "gpu_execute_wrong_signature", .expected_error = "zui: gpu_execute_wrong_signature.Backend.zuiExecute must be fn (*gpu_execute_wrong_signature.Backend, []const zui_gpu.Pass) zui_gpu.ExecuteError!void, found fn (*gpu_execute_wrong_signature.Backend, []const u8) void" },
    .{ .name = "gpu_api_wrong_type", .expected_error = "zui: gpu_api_wrong_type.Backend.zui_api must be a zui_gpu.Api, found @EnumLiteral()" },
    .{ .name = "gpu_without_surfaces", .expected_error = "zui: gpu_without_surfaces.Backend.zui_surfaces names no surface kind, so it can make no swapchain" },
    .{ .name = "gpu_unknown_declaration", .expected_error = "zui: gpu_unknown_declaration.Backend declares unknown `zuiExecuet`" },
    .{ .name = "gpu_sharing_without_fences", .expected_error = "zui: gpu_sharing_without_fences.Backend.zui_sharing includes .within_device but gpu_sharing_without_fences.Backend does not declare `zuiCreateFence`, which must be fn (*gpu_sharing_without_fences.Backend, zui_gpu.Fence) zui_gpu.ResourceError!void" },
    .{ .name = "gpu_across_processes_without_within_device", .expected_error = "zui: gpu_across_processes_without_within_device.Backend.zui_sharing includes .across_processes but not .within_device, whose fences it shares" },
    .{ .name = "gpu_fence_without_sharing", .expected_error = "zui: gpu_fence_without_sharing.Backend declares `zuiCreateFence`, but its zui_sharing does not include .within_device" },
    .{ .name = "gpu_sharing_without_native_device", .expected_error = "zui: gpu_sharing_without_native_device.Backend.zui_sharing includes .within_device but gpu_sharing_without_native_device.Backend does not declare `zuiNativeDevice`, which must be fn (*gpu_sharing_without_native_device.Backend) zui_gpu.NativeDevice" },
    .{ .name = "gpu_sharing_without_native_texture", .expected_error = "zui: gpu_sharing_without_native_texture.Backend.zui_sharing includes .within_device but gpu_sharing_without_native_texture.Backend does not declare `zuiNativeTexture`, which must be fn (*gpu_sharing_without_native_texture.Backend, zui_gpu.Texture) zui_gpu.NativeTexture" },
    .{ .name = "gpu_native_device_wrong_signature", .expected_error = "zui: gpu_native_device_wrong_signature.Backend.zuiNativeDevice must be fn (*gpu_native_device_wrong_signature.Backend) zui_gpu.NativeDevice, found fn (*const gpu_native_device_wrong_signature.Backend) gpu_vocabulary.NativeDevice" },
    .{ .name = "gpu_native_texture_without_sharing", .expected_error = "zui: gpu_native_texture_without_sharing.Backend declares `zuiNativeTexture`, but its zui_sharing does not include .within_device" },
    .{ .name = "gpu_tenancy_wrong_type", .expected_error = "zui: gpu_tenancy_wrong_type.Backend.zui_tenancy must be a zui_gpu.TenancyKinds, found @EnumLiteral()" },
    .{ .name = "gpu_adopt_without_device_case", .expected_error = "zui: gpu_adopt_without_device_case.Backend.zui_tenancy includes .adopt but zui.AdoptedDevice has no case for .opengl" },
    .{ .name = "gpu_adopt_without_device_report", .expected_error = "zui: gpu_adopt_without_device_report.Backend.zui_tenancy includes .adopt but gpu_adopt_without_device_report.Backend does not declare `zuiDeviceReport`, which must be fn (*gpu_adopt_without_device_report.Backend) zui_gpu.DeviceReport" },
    .{ .name = "host_surface_adapter_wrong_signature", .expected_error = "zui: host_surface_adapter_wrong_signature.Host.zuiSurfaceAdapter must be fn (*host_surface_adapter_wrong_signature.Host, zui.WindowId) ?zui.AdapterId, found fn (*host_surface_adapter_wrong_signature.Host) void" },
    .{ .name = "host_stream_layers_without_surface", .expected_error = "zui: host_stream_layers_without_surface.Host.zui_capabilities.stream_layers is not zero but host_stream_layers_without_surface.Host does not declare `zuiStreamSurface`, which must be fn (*host_stream_layers_without_surface.Host, zui.WindowId, zui.StreamId) ?zui.Surface" },
    .{ .name = "host_stream_surface_without_layers", .expected_error = "zui: host_stream_surface_without_layers.Host declares `zuiStreamSurface`, but its zui_capabilities.stream_layers is zero" },
    .{ .name = "host_stream_surface_wrong_signature", .expected_error = "zui: host_stream_surface_wrong_signature.Host.zuiStreamSurface must be fn (*host_stream_surface_wrong_signature.Host, zui.WindowId, zui.StreamId) ?zui.Surface, found fn (*host_stream_surface_wrong_signature.Host, host.WindowId) ?surface.Surface" },
    .{ .name = "gpu_fence_completed_wrong_signature", .expected_error = "zui: gpu_fence_completed_wrong_signature.Backend.zuiFenceCompleted must be fn (*gpu_fence_completed_wrong_signature.Backend, zui_gpu.Fence) u64, found fn (*const gpu_fence_completed_wrong_signature.Backend, gpu_vocabulary.Fence) u32" },
    .{ .name = "host_missing_poll", .expected_error = "zui: host_missing_poll.Host does not implement zui.Host: missing `zuiPoll`" },
    .{ .name = "host_wait_wrong_signature", .expected_error = "zui: host_wait_wrong_signature.Host.zuiWait must be fn (*host_wait_wrong_signature.Host, zui.NextFrame) void, found fn (*host_wait_wrong_signature.Host, u32) void" },
    .{ .name = "host_wait_and_run", .expected_error = "zui: host_wait_and_run.Host declares both `zuiWait` and `zuiRun`; zui pulls a host's loop or the platform pushes it, never both" },
    .{ .name = "host_run_wrong_signature", .expected_error = "zui: host_run_wrong_signature.Host.zuiRun must be fn (*host_run_wrong_signature.Host, std.Io, zui.WindowOptions, zui.Driver) !void, or noreturn, found fn (*host_run_wrong_signature.Host, host.Driver) void" },
    .{ .name = "app_run_on_stepped_host", .expected_error = "zui_app: app_run_on_stepped_host.PanelHost declares neither `zuiWait` nor `zuiRun`, so only the application's own loop can turn it: step a zui_app.Session(app_run_on_stepped_host.App) from that loop" },
    .{ .name = "app_wait_on_stepped_host", .expected_error = "zui_app: app_wait_on_stepped_host.PanelHost declares no `zuiWait`, so zui_app cannot wait on it; the loop that calls step waits as the zui.NextFrame it returns says" },
    .{ .name = "app_pushed_host_with_init", .expected_error = "zui_app: app_pushed_host_with_init.PageHost declares `zuiRun`, which opens and closes its window, so it declares no `init`" },
    .{ .name = "app_start_on_pushed_host", .expected_error = "zui_app: app_start_on_pushed_host.PageHost declares `zuiRun`, so it opens its own window and runs its own loop: start it with zui_app.run(app_start_on_pushed_host.App, ...)" },
    .{ .name = "host_unknown_declaration", .expected_error = "zui: host_unknown_declaration.Host declares unknown `zuiWake`" },
    .{ .name = "host_without_surfaces", .expected_error = "zui: host_without_surfaces.Host.zui_surfaces names no surface kind, so no renderer can draw into it" },
    .{ .name = "host_capabilities_wrong_type", .expected_error = "zui: host_capabilities_wrong_type.Host.zui_capabilities must be a zui.HostCapabilities, found bool" },
    .{ .name = "host_output_formats_wrong_type", .expected_error = "zui: host_output_formats_wrong_type.Host.zui_output_formats must be a zui.OutputFormats, found @EnumLiteral()" },
    .{ .name = "host_file_watch_wrong_signature", .expected_error = "zui: host_file_watch_wrong_signature.Host.zuiFileWatch.watch must be fn (*host_file_watch_wrong_signature.Host, []const u8, zui.FileChangeSink) zui.FileWatchError!void, found fn (*host_file_watch_wrong_signature.Host, []const u8) void" },
    .{ .name = "host_service_not_struct", .expected_error = "zui: host_service_not_struct.Host.zuiMenus must be a struct type, got u8" },
    .{ .name = "host_clipboard_missing_read", .expected_error = "zui: host_clipboard_missing_read.Host.zuiClipboard is missing `read`, which must be fn (*host_clipboard_missing_read.Host, zui.ServiceRequest, zui.ServiceSink) zui.ServiceError!void" },
    .{ .name = "host_clipboard_write_wrong_signature", .expected_error = "zui: host_clipboard_write_wrong_signature.Host.zuiClipboard.write must be fn (*host_clipboard_write_wrong_signature.Host, []const u8) zui.ServiceError!void, found fn (*host_clipboard_write_wrong_signature.Host, []const u8) void" },
    .{ .name = "host_notifications_wrong_signature", .expected_error = "zui: host_notifications_wrong_signature.Host.zuiNotifications.show must be fn (*host_notifications_wrong_signature.Host, zui.ServiceRequest, zui.Notification, zui.ServiceSink) zui.ServiceError!void, found fn (*host_notifications_wrong_signature.Host, []const u8) void" },
    .{ .name = "host_file_dialogs_missing_show", .expected_error = "zui: host_file_dialogs_missing_show.Host.zuiFileDialogs is missing `show`, which must be fn (*host_file_dialogs_missing_show.Host, zui.WindowId, zui.ServiceRequest, zui.FileDialog, zui.ServiceSink) zui.ServiceError!void" },
    .{ .name = "host_open_url_wrong_signature", .expected_error = "zui: host_open_url_wrong_signature.Host.zuiOpenUrl.open must be fn (*host_open_url_wrong_signature.Host, []const u8) zui.ServiceError!void, found fn (*host_open_url_wrong_signature.Host, []const u8) bool" },
    .{ .name = "host_menus_missing_popup", .expected_error = "zui: host_menus_missing_popup.Host.zuiMenus is missing `popup`, which must be fn (*host_menus_missing_popup.Host, zui.WindowId, zui.ServiceRequest, []const zui.MenuItem, [2]f32, zui.ServiceSink) zui.ServiceError!void" },
    .{ .name = "host_menu_bar_wrong_signature", .expected_error = "zui: host_menu_bar_wrong_signature.Host.zuiMenus.setBar must be fn (*host_menu_bar_wrong_signature.Host, zui.WindowId, zui.ServiceRequest, []const zui.MenuItem, zui.ServiceSink) zui.ServiceError!void, found fn (*host_menu_bar_wrong_signature.Host) void" },
    .{ .name = "host_time_zones_missing_read", .expected_error = "zui: host_time_zones_missing_read.Host.zuiTimeZones is missing `read`, which must be fn (*host_time_zones_missing_read.Host, zui.ServiceRequest, []const u8, zui.ServiceSink) zui.ServiceError!void" },
    .{ .name = "host_time_zones_wrong_signature", .expected_error = "zui: host_time_zones_wrong_signature.Host.zuiTimeZones.read must be fn (*host_time_zones_wrong_signature.Host, zui.ServiceRequest, []const u8, zui.ServiceSink) zui.ServiceError!void, found fn (*host_time_zones_wrong_signature.Host, []const u8) void" },
    .{ .name = "service_sink_not_replies", .expected_error = "zui: zui.ServiceSink.of needs a source whose publish takes a zui.ServiceReply(n), found u64" },
    .{ .name = "call_without_max_service_calls", .expected_error = "zui: call() needs Config.limits.max_service_calls above 0" },
    .{ .name = "call_answer_not_replies", .expected_error = "zui: call() answers into a source whose publish takes a zui.ServiceReply(n), but `quotes` is zui_async.Stream(u64,.{ .capacity = 4, .producers = .one })" },
    .{ .name = "app_service_without_guard", .expected_error = "zui_app: app_service_without_guard.Host has no `zuiNotifications`; guard the call with `if (zui_app.ServicesOf(app_service_without_guard.Host).has_notifications)`" },
    .{ .name = "host_semantics_wrong_signature", .expected_error = "zui: host_semantics_wrong_signature.Host.zuiSemantics must be fn (*host_semantics_wrong_signature.Host, zui.WindowId, []const zui.SemanticNode) zui.SemanticsDropped, found fn (*host_semantics_wrong_signature.Host, u32) void" },
    .{ .name = "host_chrome_regions_wrong_signature", .expected_error = "zui: host_chrome_regions_wrong_signature.Host.zuiChromeRegions must be fn (*host_chrome_regions_wrong_signature.Host, zui.WindowId, []const zui.ChromeRegion) void, found fn (*host_chrome_regions_wrong_signature.Host, []const chrome.ChromeRegion) void" },
    .{ .name = "host_custom_title_bar_without_chrome_regions", .expected_error = "zui: host_custom_title_bar_without_chrome_regions.Host.zui_capabilities.custom_title_bar is true but host_custom_title_bar_without_chrome_regions.Host does not declare zuiChromeRegions, so the OS could not move its window" },
    .{ .name = "host_many_windows_without_open", .expected_error = "zui: host_many_windows_without_open.Host declares zui_capabilities.windows = .many but not `zuiOpenWindow`, which must be fn (*host_many_windows_without_open.Host, zui.WindowOptions) zui.OpenWindowError!zui.WindowId" },
    .{ .name = "host_open_window_on_one", .expected_error = "zui: host_open_window_on_one.Host declares `zuiOpenWindow`, but its zui_capabilities.windows is .one" },
    .{ .name = "host_open_window_wrong_signature", .expected_error = "zui: host_open_window_wrong_signature.Host.zuiOpenWindow must be fn (*host_open_window_wrong_signature.Host, zui.WindowOptions) zui.OpenWindowError!zui.WindowId, found fn (*host_open_window_wrong_signature.Host, host.WindowOptions) ?host.WindowId" },
    .{ .name = "renderer_attach_without_detach", .expected_error = "zui: renderer_attach_without_detach.Renderer declares `zuiAttachSurface` without `zuiDetachSurface`; a renderer that keeps something per window declares both" },
    .{ .name = "renderer_attach_wrong_signature", .expected_error = "zui: renderer_attach_wrong_signature.Renderer.zuiAttachSurface must be fn (*renderer_attach_wrong_signature.Renderer, zui.Surface) !void, found fn (*renderer_attach_wrong_signature.Renderer, surface.Surface) bool" },
    .{ .name = "stream_without_paths", .expected_error = "zui: stream() needs Config.stream_paths set to the paths your renderer shows a stream by" },
    .{ .name = "stream_input_without_paths", .expected_error = "zui: streamInput() needs Config.stream_paths set to the paths your renderer shows a stream by" },
    .{ .name = "stream_paths_layer_alone", .expected_error = "zui: stream_paths includes .layer but no texture path, which a stream takes when its element cannot be a layer" },
    .{ .name = "stream_paths_across_processes_alone", .expected_error = "zui: stream_paths includes .texture_across_processes but not .texture_on_device, whose ring and fences it shares" },
    .{ .name = "renderer_stream_paths_layer_alone", .expected_error = "zui: renderer_stream_paths_layer_alone.Renderer.zui_stream_paths includes .layer but no texture path, which a stream takes when its element cannot be a layer" },
    .{ .name = "renderer_stream_paths_across_processes_alone", .expected_error = "zui: renderer_stream_paths_across_processes_alone.Renderer.zui_stream_paths includes .texture_across_processes but not .texture_on_device, whose ring and fences it shares" },
    .{ .name = "renderer_stream_paths_without_make", .expected_error = "zui: renderer_stream_paths_without_make.Renderer.zui_stream_paths is not empty but renderer_stream_paths_without_make.Renderer does not declare `zuiMakeStream`, which must be fn (*renderer_stream_paths_without_make.Renderer, zui.StreamOptions) zui.StreamError!zui.StreamHandle" },
    .{ .name = "renderer_stream_paths_without_destroy", .expected_error = "zui: renderer_stream_paths_without_destroy.Renderer.zui_stream_paths is not empty but renderer_stream_paths_without_destroy.Renderer does not declare `zuiDestroyStream`, which must be fn (*renderer_stream_paths_without_destroy.Renderer, zui.StreamId) void" },
    .{ .name = "renderer_stream_paths_without_producer", .expected_error = "zui: renderer_stream_paths_without_producer.Renderer.zui_stream_paths is not empty but renderer_stream_paths_without_producer.Renderer does not declare `zuiStreamProducer`, which must be fn (*renderer_stream_paths_without_producer.Renderer, zui.StreamId) zui.StreamProducer" },
    .{ .name = "renderer_stream_paths_without_export", .expected_error = "zui: renderer_stream_paths_without_export.Renderer.zui_stream_paths is not empty but renderer_stream_paths_without_export.Renderer does not declare `zuiExportStream`, which must be fn (*renderer_stream_paths_without_export.Renderer, zui.StreamId) zui.StreamError!zui.StreamExport" },
    .{ .name = "renderer_stream_paths_without_report", .expected_error = "zui: renderer_stream_paths_without_report.Renderer.zui_stream_paths is not empty but renderer_stream_paths_without_report.Renderer does not declare `zuiStreamReport`, which must be fn (*const renderer_stream_paths_without_report.Renderer, zui.StreamId) zui.StreamReport" },
    .{ .name = "renderer_stream_layer_without_surface", .expected_error = "zui: renderer_stream_layer_without_surface.Renderer.zui_stream_paths includes .layer but renderer_stream_layer_without_surface.Renderer does not declare `zuiStreamSurface`, which must be fn (*renderer_stream_layer_without_surface.Renderer, zui.StreamId, ?zui.Surface) void" },
    .{ .name = "renderer_stream_call_without_paths", .expected_error = "zui: renderer_stream_call_without_paths.Renderer declares `zuiMakeStream`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_make_stream_wrong_signature", .expected_error = "zui: renderer_make_stream_wrong_signature.Renderer.zuiMakeStream must be fn (*renderer_make_stream_wrong_signature.Renderer, zui.StreamOptions) zui.StreamError!zui.StreamHandle, found fn (*renderer_make_stream_wrong_signature.Renderer) void" },
    .{ .name = "renderer_stream_destroy_without_paths", .expected_error = "zui: renderer_stream_destroy_without_paths.Renderer declares `zuiDestroyStream`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_stream_destroy_wrong_signature", .expected_error = "zui: renderer_stream_destroy_wrong_signature.Renderer.zuiDestroyStream must be fn (*renderer_stream_destroy_wrong_signature.Renderer, zui.StreamId) void, found fn (*renderer_stream_destroy_wrong_signature.Renderer) void" },
    .{ .name = "renderer_stream_producer_without_paths", .expected_error = "zui: renderer_stream_producer_without_paths.Renderer declares `zuiStreamProducer`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_stream_producer_wrong_signature", .expected_error = "zui: renderer_stream_producer_wrong_signature.Renderer.zuiStreamProducer must be fn (*renderer_stream_producer_wrong_signature.Renderer, zui.StreamId) zui.StreamProducer, found fn (*renderer_stream_producer_wrong_signature.Renderer) void" },
    .{ .name = "renderer_stream_export_without_paths", .expected_error = "zui: renderer_stream_export_without_paths.Renderer declares `zuiExportStream`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_stream_export_wrong_signature", .expected_error = "zui: renderer_stream_export_wrong_signature.Renderer.zuiExportStream must be fn (*renderer_stream_export_wrong_signature.Renderer, zui.StreamId) zui.StreamError!zui.StreamExport, found fn (*renderer_stream_export_wrong_signature.Renderer) void" },
    .{ .name = "renderer_stream_report_without_paths", .expected_error = "zui: renderer_stream_report_without_paths.Renderer declares `zuiStreamReport`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_stream_report_wrong_signature", .expected_error = "zui: renderer_stream_report_wrong_signature.Renderer.zuiStreamReport must be fn (*const renderer_stream_report_wrong_signature.Renderer, zui.StreamId) zui.StreamReport, found fn (*renderer_stream_report_wrong_signature.Renderer) void" },
    .{ .name = "renderer_stream_surface_without_paths", .expected_error = "zui: renderer_stream_surface_without_paths.Renderer declares `zuiStreamSurface`, but its zui_stream_paths is empty" },
    .{ .name = "renderer_stream_surface_wrong_signature", .expected_error = "zui: renderer_stream_surface_wrong_signature.Renderer.zuiStreamSurface must be fn (*renderer_stream_surface_wrong_signature.Renderer, zui.StreamId, ?zui.Surface) void, found fn (*renderer_stream_surface_wrong_signature.Renderer) void" },
    .{ .name = "host_and_renderer_share_no_surface", .expected_error = "zui: host_and_renderer_share_no_surface.Host and host_and_renderer_share_no_surface.Renderer share no surface kind: the host gives .x11, the renderer draws into .win32, .wayland" },
    .{ .name = "host_and_renderer_share_no_present_path", .expected_error = "zui: host_and_renderer_share_no_present_path.Host and host_and_renderer_share_no_present_path.Renderer share no present path: the host offers .cells, the renderer accepts .wire, .target" },
    .{ .name = "host_present_paths_wrong_type", .expected_error = "zui: host_present_paths_wrong_type.Host.zui_present_paths must be a zui.PresentPaths, found @EnumLiteral()" },
    .{ .name = "host_present_paths_without_surface_path", .expected_error = "zui: host_present_paths_without_surface_path.Host.zui_surfaces includes .offscreen, which presents through .target, but host_present_paths_without_surface_path.Host.zui_present_paths does not include .target" },
    .{ .name = "renderer_present_paths_without_surface_path", .expected_error = "zui: renderer_present_paths_without_surface_path.Renderer.zui_surfaces includes .wayland, which presents through .native_window, but renderer_present_paths_without_surface_path.Renderer.zui_present_paths does not include .native_window" },
    .{ .name = "host_frame_clock_without_presenting", .expected_error = "zui: host_frame_clock_without_presenting.Host declares `zuiFrameClock` without `zuiPresenting`; a host that keeps a frame clock declares both" },
    .{ .name = "host_frame_clock_wrong_signature", .expected_error = "zui: host_frame_clock_wrong_signature.Host.zuiFrameClock must be fn (*host_frame_clock_wrong_signature.Host, zui.WindowId) zui.FrameClock, found fn (*host_frame_clock_wrong_signature.Host) record.FrameClock" },
    .{ .name = "tracer_not_struct", .expected_error = "zui: Tracer must be a struct type, got u32" },
    .{ .name = "tracer_missing_end", .expected_error = "zui: tracer_missing_end.Tracer does not implement zui.Tracer: missing `zuiEnd`" },
    .{ .name = "tracer_begin_not_comptime", .expected_error = "zui: tracer_begin_not_comptime.Tracer.zuiBegin must be fn (comptime zone: zui.TraceZone) Span, found fn (trace.TraceZone) u32" },
    .{ .name = "tracer_end_wrong_signature", .expected_error = "zui: tracer_end_wrong_signature.Tracer.zuiEnd must be fn (u32) void, the span zuiBegin returns, found fn (u64) void" },
    .{ .name = "tracer_unknown_declaration", .expected_error = "zui: tracer_unknown_declaration.Tracer declares unknown `zuiFrameMark`" },
    .{ .name = "sources_not_struct", .expected_error = "zui: Sources must be a struct type, got u32" },
    .{ .name = "sources_field_not_source", .expected_error = "zui: sources_field_not_source.AppSources.count must be a struct type implementing zui.Source, got u32" },
    .{ .name = "sources_missing_swap", .expected_error = "zui: sources_missing_swap.AppSources.quotes does not implement zui.Source: missing `zuiSwap`" },
    .{ .name = "sources_missing_delivery", .expected_error = "zui: sources_missing_delivery.AppSources.quotes does not implement zui.Source: missing `Delivery`" },
    .{ .name = "sources_swap_wrong_signature", .expected_error = "zui: sources_swap_wrong_signature.AppSources.quotes.zuiSwap must be fn (*sources_swap_wrong_signature.Quotes) void, found fn (*const sources_swap_wrong_signature.Quotes) void" },
    .{ .name = "sources_pending_wrong_signature", .expected_error = "zui: sources_pending_wrong_signature.AppSources.quotes.zuiPending must be fn (*const sources_pending_wrong_signature.Quotes) bool, found fn (*sources_pending_wrong_signature.Quotes) bool" },
    .{ .name = "sources_unknown_declaration", .expected_error = "zui: sources_unknown_declaration.AppSources.quotes declares unknown `zuiPendng`" },
    .{ .name = "source_without_sources", .expected_error = "zui: source() needs Config.Sources set to a struct of sources" },
    .{ .name = "source_not_in_sources", .expected_error = "enum 'meta.FieldEnum(source_not_in_sources.AppSources)' has no member named 'quotez'" },
    .{ .name = "status_failed_on_infallible", .expected_error = "enum '@typeInfo(sources.StatusWithProgress(u32,void)).@\"union\".tag_type.?' has no member named 'failed'" },
    .{ .name = "status_missing_prong", .expected_error = "switch must handle all possibilities" },
    .{ .name = "async_stream_capacity", .expected_error = "zui_async: Stream capacity must be a power of two, got 100" },
    .{ .name = "async_keyed_progress_too_large", .expected_error = "zui_async: KeyedLoads Progress must fit in a usize, got [3]f64" },
    .{ .name = "async_keyed_no_capacity", .expected_error = "zui_async: KeyedLoads capacity must be at least 1" },
    .{ .name = "async_release_without_ownership", .expected_error = "zui_async: toRelease() needs .owns_resources = true" },
    .{ .name = "testing_deliver_nothing", .expected_error = "zui_testing: frameDelivering cannot deliver nothing to `other`, whose Delivery is neither optional nor declares `empty`; give it a delivery" },
    .{ .name = "widgets_slider_on_bool", .expected_error = "zui_widgets: slider needs a pointer to an integer or float, got *bool" },
    .{ .name = "widgets_tag_labels_missing_tag", .expected_error = "missing struct field: columns" },
    .{ .name = "widgets_async_image_without_status", .expected_error = "zui_widgets: asyncImage needs a source with a status, a tagged union with a `ready` field or a value whose `status()` returns one, got u32" },
    .{ .name = "widgets_async_image_wrong_handle", .expected_error = "zui_widgets: asyncImage's source is ready with []const u8, not the context's ImageHandle, u32" },
    .{ .name = "appearance_not_widgets", .expected_error = "zui_appearance: of needs a zui_widgets.Widgets(Ui, Skin), got u32" },
    .{ .name = "appearance_state_not_tokens", .expected_error = "zui_appearance: State needs a zui.design.Tokens(Ui, ExtraRoles), got u32" },
    .{ .name = "appearance_panel_listed_twice", .expected_error = "zui_appearance: the panel lists `spacing` twice" },
    .{ .name = "appearance_panel_of_none", .expected_error = "zui_appearance: a panel lists no settings" },
    .{ .name = "widgets_data_not_widgets", .expected_error = "zui_widgets_data: of needs a zui_widgets.Widgets(Ui, Skin), got u32" },
    .{ .name = "widgets_data_property_grid_uneditable_field", .expected_error = "zui_widgets_data: propertyGrid cannot edit widgets_data_property_grid_uneditable_field.Layer.on_change, a *const fn () void; hide it with `.fields.on_change = .{ .hidden = true }` in its zui_inspector" },
    .{ .name = "widgets_data_drop_zone_payload_without_gestures", .expected_error = "zui_widgets_data: dropZone takes a dragged widgets_data_drop_zone_payload_without_gestures.Crate only in a context with Config.features.gestures = true; give it void to take files alone" },
    .{ .name = "widgets_data_color_picker_not_a_color", .expected_error = "zui_widgets_data: colorPicker needs a *zui.Color or a *zui.ExtendedColor, got *u32" },
    .{ .name = "widgets_views_not_widgets", .expected_error = "zui_widgets_views: of needs a zui_widgets.Widgets(Ui, Skin), got u32" },
    .{ .name = "widgets_views_code_view_lines_without_count", .expected_error = "zui_widgets_views: codeView needs its lines as a slice of []const u8 or a value with `count()` and `line(index)`, got u32" },
    .{ .name = "widgets_views_chart_seven_series", .expected_error = "zui_widgets_views: a chart draws at most 6 series, got 7; show the rest in a table" },
    .{ .name = "widgets_views_chart_series_slice", .expected_error = "zui_widgets_views: chart needs its series as a pointer to an array of zui_widgets_views.Series, got []const zui_widgets_views.Series" },
    .{ .name = "widgets_data_table_rows_without_count", .expected_error = "zui_widgets_data: table needs its rows as a slice of widgets_data_table_rows_without_count.Row or a value with `count()` and `row(index)`, got u32" },
    .{ .name = "widgets_async_image_unknown_status", .expected_error = "zui_widgets: asyncImage's source status widgets_async_image_unknown_status.Loaded has `downloading`, which is none of idle, running, ready, failed and canceled" },
    .{ .name = "reflect_misspelled_option", .expected_error = "no field named 'volum' in struct 'zui_reflect.FieldOptionsOf(reflect_misspelled_option.Settings)'" },
    .{ .name = "reflect_untyped_options", .expected_error = "; declare it as `pub const zui_inspector: zui_reflect.Options(@This())` so misspelled options fail to compile" },
    .{ .name = "reflect_unsupported_field", .expected_error = "zui_reflect: reflect_unsupported_field.Settings.on_change is *const fn () void, which the inspector cannot edit; hide it with `.fields.on_change = .{ .hidden = true }`" },
    .{ .name = "reflect_range_on_bool", .expected_error = "zui_reflect: reflect_range_on_bool.Settings.fullscreen is bool; min, max and step only apply to numbers" },
    .{ .name = "reflect_min_above_max", .expected_error = "zui_reflect: reflect_min_above_max.Settings.max_fps has min 240 above max 30" },
    .{ .name = "app_missing_declare", .expected_error = "zui_app: app_missing_declare.App does not implement zui_app's application: missing `zuiDeclare`" },
    .{ .name = "app_declare_wrong_signature", .expected_error = "zui_app: app_declare_wrong_signature.App.zuiDeclare must be fn (*app_declare_wrong_signature.App, *Ui) void, or fn (*app_declare_wrong_signature.App, *Ui, zui.WindowId) void for many windows, where Ui is a zui.Context" },
    .{ .name = "app_unknown_declaration", .expected_error = "zui_app: app_unknown_declaration.App declares unknown `zuiLoder`" },
    .{ .name = "app_field_without_default", .expected_error = "zui_app: app_field_without_default.App has no `init`, so every field needs a default; `window_count` has none" },
    .{ .name = "app_without_sources_field", .expected_error = "zui_app: app_without_sources_field.App needs a field `sources: app_without_sources_field.AppSources`, the Config's Sources or a pointer to them, for zui_app to swap" },
    .{ .name = "app_text_not_declared", .expected_error = "zui_app: app_text_not_declared.App's Ui measures text with app_text_not_declared.Fonts, which zui_app makes only when app_text_not_declared.App declares `pub const Text = app_text_not_declared.Fonts`" },
    .{ .name = "app_text_font_system_not_a_struct", .expected_error = "zui_gallery: the Text must be a font system's struct, such as zui_truetype.Text, got u16" },
    .{ .name = "app_text_font_system_without_add_font", .expected_error = "zui_gallery: app_text_font_system_without_add_font.MeasuringOnly has no `addFont`; the gallery's Text is a font system that adds font files and measures with them, such as zui_truetype.Text" },
    .{ .name = "app_text_font_system_without_fingerprint", .expected_error = "zui_gallery: app_text_font_system_without_fingerprint.Unfingerprinted has no `zuiFingerprint`; the gallery's Text is a font system that adds font files and measures with them, such as zui_truetype.Text" },
    .{ .name = "app_text_mismatch", .expected_error = "zui_app: app_text_mismatch.App.Text is app_text_mismatch.OtherFonts, but its Ui measures text with app_text_mismatch.Fonts" },
    .{ .name = "app_renderer_init_anytype_text_wrong_surface", .expected_error = "zui_app: app_renderer_init_anytype_text_wrong_surface.FontsRenderer.init must be fn (*app_renderer_init_anytype_text_wrong_surface.FontsRenderer, zui.RendererSetup, *const app_renderer_init_anytype_text_wrong_surface.Fonts) !void, or take its text as `anytype`" },
    .{ .name = "app_renderer_init_wrong_text", .expected_error = "zui_app: app_renderer_init_wrong_text.FontsRenderer.init must be fn (*app_renderer_init_wrong_text.FontsRenderer, zui.RendererSetup, *const app_renderer_init_wrong_text.Fonts) !void, found fn (*app_renderer_init_wrong_text.FontsRenderer, surface.RendererSetup, *const u8) error{OutOfMemory}!void" },
    .{ .name = "app_renderer_init_takes_surface", .expected_error = "zui_app: app_renderer_init_takes_surface.SurfaceRenderer.init must be fn (*app_renderer_init_takes_surface.SurfaceRenderer, zui.RendererSetup) !void, found fn (*app_renderer_init_takes_surface.SurfaceRenderer, surface.Surface) error{OutOfMemory}!void" },
    .{ .name = "app_record_wrong_signature", .expected_error = "zui_app: app_record_wrong_signature.App.zuiRecord must be fn (*app_record_wrong_signature.App, *zui.RecordBuilder) void, found fn (*app_record_wrong_signature.App, *const record.RecordBuilder) void" },
    .{ .name = "app_observe_wrong_signature", .expected_error = "zui_app: app_observe_wrong_signature.App.zuiObserve must be fn (*app_observe_wrong_signature.App, *const Ui, *const Ui.Frame) void" },
    .{ .name = "app_open_window_one_host", .expected_error = "zui_app: app_open_window_one_host.Host opens one window (its zui_capabilities.windows is .one), so app_open_window_one_host.App cannot open another" },
    .{ .name = "app_windows_without_sources", .expected_error = "zui_app: app_windows_without_sources.App declares each window's UI, so it needs `pub fn zuiSources(app: *app_windows_without_sources.App, window: zui.WindowId) *app_windows_without_sources.AppSources`, the sources of each window's context" },
    .{ .name = "app_window_loader_wrong_signature", .expected_error = "zui_app: app_window_loader_wrong_signature.App.zuiLoader must be fn (*app_window_loader_wrong_signature.App, *const Ui, zui.WindowId, std.Io) void, since its zuiDeclare takes a zui.WindowId, found fn (*app_window_loader_wrong_signature.App, host.WindowId) void" },
    .{ .name = "app_window_closed_one_window", .expected_error = "zui_app: app_window_closed_one_window.App declares `zuiWindowClosed`, but its zuiDeclare takes no zui.WindowId, so it has one window" },
    .{ .name = "testing_snapshot_placement_not_a_placement", .expected_error = "zui_testing: SnapshotPlacement.of takes a union with the cases `pixel_grid` and `cells: [2]f32`, as zui_glyphs.Placement has, got u8" },
    .{ .name = "testing_many_windows_harness", .expected_error = "zui_testing: testing_many_windows_harness.Harness tests a host with many windows, so it must declare `fn postTo(self, window: zui.WindowId, event: zui.Event) bool`" },
    .{ .name = "app_host_without_init", .expected_error = "zui_app: app_host_without_init.OffscreenHost must declare `pub fn init(self: *app_host_without_init.OffscreenHost, io: std.Io, window: zui.WindowOptions) !void`, which opens its window" },
    .{ .name = "wire_delivery_holds_pointer", .expected_error = "zui_wire: delivery of source `catalog` holds a pointer (*const wire_delivery_holds_pointer.Catalog); declare zuiSerialize on it to send it" },
    .{ .name = "wire_image_handle_holds_pointer", .expected_error = "zui_wire: ImageHandle holds a pointer (*const wire_image_handle_holds_pointer.Texture); declare zuiSerialize on it to send it" },
    .{ .name = "wire_serialize_without_deserialize", .expected_error = "zui_wire: wire_serialize_without_deserialize.Handle declares zuiSerialize but not zuiDeserialize" },
    .{ .name = "debug_without_text", .expected_error = "zui_debug: Inspector needs a context with Config.Text, which draws its panel" },
    .{ .name = "stats_zone_timer_inner_not_tracer", .expected_error = "zui_stats: ZoneTimer passes its zones on to a tracer or to void, got stats_zone_timer_inner_not_tracer.Fonts" },
    .{ .name = "stats_writer_at_no_level", .expected_error = "zui_stats: Writer takes .basic or .detailed, got .off" },
    .{ .name = "stats_sample_at_no_level", .expected_error = "zui_stats: Sample takes .basic or .detailed, got .off" },
    .{ .name = "stats_slot_at_no_level", .expected_error = "zui_stats: Slot takes .basic or .detailed, got .off" },
    .{ .name = "stats_too_many_limits", .expected_error = "zui_stats: a sample has room for 25 limits, but zui.Limit has 26; raise limit_room and format_version" },
    .{ .name = "stats_too_many_zones", .expected_error = "zui_stats: a sample has room for 28 zones, but zui.TraceZone has 29; raise zone_room and format_version" },
    .{ .name = "debug_zone_timer_inner_not_tracer", .expected_error = "zui_debug: ZoneTimer passes its zones on to a tracer or to void, got debug_zone_timer_inner_not_tracer.Fonts" },
    .{ .name = "debug_theme_changes_not_file_changes", .expected_error = "zui_debug: Sources.theme_files is not a stream of zui.FileChange, such as zui_async.Stream(zui.FileChange, ...)" },
    .{ .name = "debug_theme_source_not_theme", .expected_error = "zui_debug: Sources.theme does not hold the panel's theme, as a zui_async.Latest(zui_debug.PanelTheme(FontId, Color)) does" },
    .{ .name = "motion_value_not_animatable", .expected_error = "zui_motion: cannot animate u32; animate f32, [N]f32, zui.Color, zui.ExtendedColor or a struct of them" },
    .{ .name = "text_fingerprint_wrong_signature", .expected_error = "zui: text_fingerprint_wrong_signature.Text.zuiFingerprint must be fn (*const text_fingerprint_wrong_signature.Text) u64, found fn (*text_fingerprint_wrong_signature.Text) u32" },
    .{ .name = "text_segment_wrong_signature", .expected_error = "zui: text_segment_wrong_signature.Text.zuiSegment must be fn (*text_segment_wrong_signature.Text, []const u8, *text.BreakSink) void, found fn (*text_segment_wrong_signature.Text, []const u8, []u32) void" },
    .{ .name = "color_ramp_too_few_steps", .expected_error = "zui_color: ramp needs at least 2 steps, one for each end; got 0" },
    .{ .name = "color_lightness_scale_too_few_steps", .expected_error = "zui_color: lightnessScale needs at least 2 steps, one for each end; got 1" },
    .{ .name = "design_status_roles_collapse", .expected_error = "zui_design: demo.design's danger and success are 0.13 apart in lightness under protanopia in light high contrast, need 0.15; success at L 0.43 passes" },
    .{ .name = "design_icon_font_without_icons", .expected_error = "zui_design: demo.design names an icon font in type.fonts.icons but gives no icons, each zui.design.Icon's codepoint in it" },
    .{ .name = "design_icons_without_font", .expected_error = "zui_design: demo.design gives icons but names no icon font in type.fonts.icons to draw them in" },
    .{ .name = "design_corner_radius_not_control", .expected_error = "zui_design: demo.design's factors.corner_radius is .smooth, but its shapes.control is .sharp; give the control the size its factors preset" },
    .{ .name = "design_light_page_below_turn", .expected_error = "zui_design: demo.design's light page is L 0.52, darker than the turn at L 0.70; give a light page at L 0.70 or above" },
    .{ .name = "design_dark_page_above_turn", .expected_error = "zui_design: demo.design's dark page is L 0.74, at or above the turn at L 0.70; give a dark page below L 0.70" },
    .{ .name = "design_contrast_off_the_dial", .expected_error = "zui_design: Preferences.contrast is 1.5; a dial is from 0 to 1" },
    .{ .name = "design_transparency_off_the_dial", .expected_error = "zui_design: Preferences.transparency is 1.5; a dial is from 0 to 1" },
    .{ .name = "design_material_alpha_out_of_range", .expected_error = "zui_design: demo.design's materials.chrome has an alpha of 1.2; give one above 0 and at most 1" },
    .{ .name = "design_material_blurs_by_nothing", .expected_error = "zui_design: demo.design's materials.overlay blurs by a radius of 0; give one above 0, or make it .translucent" },
    .{ .name = "design_factor_without_description", .expected_error = "zui_design: zui.design.Factors.border_width has no description in zui_design.settings" },
    .{ .name = "design_need_without_description", .expected_error = "zui_design: zui_design.Choices.pointer has no description in zui_design.settings" },
    .{ .name = "design_choose_design", .expected_error = "zui_design: choose cannot choose a design; resolve that design and set Choices.factors to null" },
    .{ .name = "design_pin_unknown_role", .expected_error = "zui_design: demo.design pins `brnad`, which is neither a zui.design.ColorRole nor a role of design_pin_unknown_role.Roles" },
    .{ .name = "design_pin_not_a_color_role", .expected_error = "zui_design: demo.design pins `surfce`, which is not a zui.design.ColorRole" },
    .{ .name = "design_pin_twice", .expected_error = "zui_design: demo.design pins `surface` twice" },
    .{ .name = "design_pin_unchecked_without_reason", .expected_error = "zui_design: demo.design's pin of `surface_raised` is `.unchecked` but gives no reason" },
    .{ .name = "design_pins_both_of_a_pair", .expected_error = "zui_design: demo.design's on_brand on brand is Lc 58 in light, needs 75, and both are pinned; give one another color, or mark its pin `.unchecked` with its reason" },
    .{ .name = "design_pin_misses_target", .expected_error = "zui_design: demo.design's on_surface on surface_raised is Lc 72 in dark, needs 75; on_surface at L 0.98 passes" },
    .{ .name = "design_pin_no_partner_passes", .expected_error = "zui_design: demo.design's on_surface on surface_raised is Lc 76 in dark high contrast, needs 90; surface_raised is pinned, and no lightness of on_surface passes with it; give surface_raised another color, or mark its pin `.unchecked` with its reason" },
    .{ .name = "design_pin_on_shared_role", .expected_error = "zui_design: demo.design's chart_line on surface is Lc 11 in light, needs 75; chart_line is pinned, and surface, which every component shares, does not move for it; give chart_line another color, or mark its pin `.unchecked` with its reason" },
    .{ .name = "skin_not_a_struct", .expected_error = "zui_widgets: a skin must be a struct type, got u32" },
    .{ .name = "skin_unknown_declaration", .expected_error = "zui_widgets: skin_unknown_declaration.Skin declares unknown `zuiStlye`" },
    .{ .name = "skin_missing_style", .expected_error = "zui_widgets: skin_missing_style.Skin does not implement the skin contract: missing `zuiStyle`" },
    .{ .name = "skin_wrong_style_signature", .expected_error = "zui_widgets: skin_wrong_style_signature.Skin.zuiStyle must be fn (*const skin_wrong_style_signature.Skin, zui_widgets.Part, zui.WidgetState, *const zui.Environment) zui_widgets.Style(Ui), found fn (*const skin_wrong_style_signature.Skin, zui_widgets.Part, interaction.WidgetState) zui_widgets.Style(context.Context(.{ .limits = .{ ... }, .Text = skin_wrong_style_signature.Text, .Sources = void, .commands = .{ ... }, .ImageHandle = void, .CustomData = void, .MaterialHandle = void, .FontId = u16, .Color = style.Color, .extended_color = false, .corner_shapes = .{ ... }, .stream_paths = .{ ... }, .features = .{ ... }, .frames_in_flight = 2 }))" },
    .{ .name = "skin_wrong_icon_signature", .expected_error = "zui_widgets: skin_wrong_icon_signature.Skin.zuiIcon must be fn (*const skin_wrong_icon_signature.Skin, zui.design.Icon) ?zui.design.IconGlyph, found fn (*const skin_wrong_icon_signature.Skin, design.Icon) []const u8" },
    .{ .name = "appearance_missing_part", .expected_error = "zui: appearance_missing_part.Chip's appearance has no part `container` of appearance_missing_part.Chip.Part" },
    .{ .name = "appearance_text_without_on", .expected_error = "zui: appearance_text_without_on.Chip.label draws text but names no part it is drawn `.on`" },
    .{ .name = "appearance_icon_without_on", .expected_error = "zui: appearance_icon_without_on.Chip.close draws an icon but names no part it is drawn `.on`" },
    .{ .name = "appearance_on_unknown_part", .expected_error = "zui: appearance_on_unknown_part.Chip.label is drawn on `badge`, which is not a part of appearance_on_unknown_part.Chip.Part" },
    .{ .name = "appearance_unchecked_without_reason", .expected_error = "zui: appearance_unchecked_without_reason.Chip.close's `.unchecked` color needs a reason" },
    .{ .name = "appearance_on_part_without_surface", .expected_error = "zui: appearance_on_part_without_surface.Chip.label is drawn on `close`, which has no surface" },
    .{ .name = "appearance_text_and_icon", .expected_error = "zui: appearance_text_and_icon.Chip.close draws both text and an icon; give each a part of its own" },
    .{ .name = "appearance_without_part", .expected_error = "zui: appearance_without_part.Chip declares no `Part`, the enum of its parts" },
    .{ .name = "appearance_not_declared", .expected_error = "zui: appearance_not_declared.Chip declares no `zuiAppearance`" },
    .{ .name = "appearance_of_another_part", .expected_error = "zui: appearance_of_another_part.Chip.zuiAppearance must be a zui.design.Appearance(appearance_of_another_part.Chip.Part, …)" },
    .{ .name = "appearance_part_not_enum", .expected_error = "zui: an appearance's Part must be an enum, got appearance_part_not_enum.Chip.Part" },
    .{ .name = "appearance_extra_roles_mismatch", .expected_error = "zui: appearance_extra_roles_mismatch.Badge's appearance names the extra roles appearance_extra_roles_mismatch.Roles, but the tokens' extra roles are void" },
    .{ .name = "appearance_unknown_declaration", .expected_error = "zui: appearance_unknown_declaration.Chip declares unknown `zuiDistinguis`" },
    .{ .name = "distinguish_not_a_pair", .expected_error = "zui: each entry of distinguish_not_a_pair.Chip.zuiDistinguish is two parts, or a part and two states" },
    .{ .name = "distinguish_unknown_part", .expected_error = "zui: distinguish_unknown_part.Chip.zuiDistinguish names `badge`, which is not a part of distinguish_unknown_part.Chip.Part" },
    .{ .name = "distinguish_unknown_state", .expected_error = "zui: distinguish_unknown_state.Chip.zuiDistinguish names `normal`, which is not a zui.WidgetState" },
    .{ .name = "distinguish_without_cue", .expected_error = "zui_design: under demo.design, distinguish_without_cue.Chip's container and container_selected are 0.01 apart in lightness under protanopia in light, need 0.15; give one a `.cue` that is not color" },
    .{ .name = "previews_of_two_types", .expected_error = "zui: previews_of_two_types.Chip.zuiPreviews.count is a u32, but .short is a previews_of_two_types.Chip.Content; every preview is the same type" },
    .{ .name = "distinguish_states_without_cue", .expected_error = "zui_design: under demo.design, distinguish_states_without_cue.Chip.close's idle and hovered layers are 0.03 apart in lightness under protanopia in light, need 0.15; give it a `.cue` that is not color" },
    .{ .name = "extra_roles_not_enum", .expected_error = "zui: ExtraRoles must be an enum or void, got u8" },
    .{ .name = "extra_roles_shadow_color_role", .expected_error = "zui: extra_roles_shadow_color_role.Roles's `accent` is already a zui.design.ColorRole" },
    .{ .name = "extra_roles_without_pairs", .expected_error = "zui: extra_roles_without_pairs.Roles declares no `zuiPairs`, the role each of its roles pairs with" },
    .{ .name = "extra_roles_unpaired_role", .expected_error = "zui: extra_roles_unpaired_role.Roles.zuiPairs gives no pair for `on_brand`" },
    .{ .name = "extra_roles_pair_and_kind", .expected_error = "zui: extra_roles_pair_and_kind.Roles gives `panel` both a pair in zuiPairs and a kind in zuiKinds; give it one" },
    .{ .name = "extra_roles_kinds_unknown_role", .expected_error = "zui: extra_roles_kinds_unknown_role.Roles.zuiKinds names `logo`, which is not a role of extra_roles_kinds_unknown_role.Roles" },
    .{ .name = "extra_roles_kind_not_surface_kind", .expected_error = "zui: extra_roles_kind_not_surface_kind.Roles.zuiKinds.panel must be a zui.design.SurfaceKind, got comptime_int" },
    .{ .name = "extra_roles_pair_unknown_role", .expected_error = "zui: extra_roles_pair_unknown_role.Roles.zuiPairs pairs `brand` with `logo`, which is neither a zui.design.ColorRole nor a role of extra_roles_pair_unknown_role.Roles" },
    .{ .name = "module_import_outside_graph", .expected_error = "no module named 'zui_fixture_lower' available within module 'zui_fixture_upper'" },
    .{ .name = "extra_roles_pairs_unknown_key", .expected_error = "zui: extra_roles_pairs_unknown_key.Roles.zuiPairs names `logo`, which is not a role of extra_roles_pairs_unknown_key.Roles" },
    .{ .name = "profile_zone_not_source", .expected_error = "zui_profile: zone takes @src(), a std.builtin.SourceLocation, got *const [6:0]u8" },
    .{ .name = "profile_mark_label_not_string", .expected_error = "zui_profile: mark takes a comptime-known string as its label, got u32" },
    .{ .name = "profile_region_label_not_string", .expected_error = "zui_profile: region takes a comptime-known string as its label, got u32" },
    .{ .name = "profile_tracer_over_not_tracer", .expected_error = "zui_profile: TracerOver passes its zones on to a tracer or to void, got profile_tracer_over_not_tracer.Fonts" },
    .{ .name = "profile_io_not_io", .expected_error = "zui_profile: Io wraps a std.Io, got *Io.Threaded" },
    .{ .name = "profile_observe_not_context", .expected_error = "zui_profile: observe takes a zui.Context type, got profile_observe_not_context.App" },
    .{ .name = "profile_config_max_threads", .expected_error = "zui_profile: Config.max_threads must be from 1 to 1024, got 0" },
    .{ .name = "profile_config_max_zones", .expected_error = "zui_profile: Config.max_zones must be from 1 to 60000, got 60001" },
    .{ .name = "profile_config_wait_frames", .expected_error = "zui_profile: Config.wait_frames must be from 0 to 32, got 33" },
    .{ .name = "profile_config_max_modules", .expected_error = "zui_profile: Config.max_modules must be from 1 to 4096, got 0" },
    .{ .name = "profile_config_max_regions", .expected_error = "zui_profile: Config.max_regions must be from 0 to 4096, got 4097" },
    .{ .name = "profile_config_stack_depth", .expected_error = "zui_profile: Config.sampling.stack_depth must be from 1 to 127, got 0" },
    .{ .name = "profile_config_frequency", .expected_error = "zui_profile: Config.sampling.frequency_hz must be from 0 to 10000, got 10001" },
    .{ .name = "profile_config_records_per_ring", .expected_error = "zui_profile: Config.records_per_ring must be a power of two from 64 to 16777216, got 1000" },
    .{ .name = "profile_config_chunk_records", .expected_error = "zui_profile: Config.chunk_records must be a power of two no larger than records_per_ring, got 8192 with records_per_ring 4096" },
    .{ .name = "profile_config_bytes_per_thread", .expected_error = "zui_profile: Config.sampling.bytes_per_thread must be a power of two of at least 4096, got 100000" },
    .{ .name = "profile_config_max_pending_tasks", .expected_error = "zui_profile: Config.max_pending_tasks must be from 1 to 65535, got 0" },

    .{ .name = "locale_missing_key", .expected_error = "zui_locale: fr has no message unread_messages, which en has" },
    .{ .name = "locale_extra_key", .expected_error = "zui_locale: fr has a message unread_mesages, which en does not" },
    .{ .name = "locale_extra_placeholder", .expected_error = "zui_locale: fr's greeting has the placeholder {nom:text.32}, which en's does not" },
    .{ .name = "locale_lacking_placeholder", .expected_error = "zui_locale: fr's greeting lacks the placeholder {name:text.32}, which en's has" },
    .{ .name = "locale_placeholder_type", .expected_error = "zui_locale: fr's last_sync has {when:date}, where en's has {when:datetime}" },
    .{ .name = "locale_placeholder_text_bytes", .expected_error = "zui_locale: fr's greeting has {name:text.16}, where en's has {name:text.32}" },
    .{ .name = "locale_placeholder_inconsistent", .expected_error = "zui_locale: en's greeting has {name:int}, where en's has {name:text}" },
    .{ .name = "locale_argument_missing", .expected_error = "zui_locale: unread_messages needs the argument count, an int" },
    .{ .name = "locale_argument_mistyped", .expected_error = "zui_locale: unread_messages takes count as an int, an integer that fits in i64, got u64" },
    .{ .name = "locale_argument_extra", .expected_error = "zui_locale: unread_messages has no placeholder cuont; it has count" },
    .{ .name = "locale_arguments_not_struct", .expected_error = "zui_locale: window_title takes its arguments as a struct, got comptime_int" },
    .{ .name = "locale_choose_undeclared", .expected_error = "zui_locale: choose names nl, which the catalog does not declare; it declares en, fr, de, ja" },
    .{ .name = "locale_load_undeclared", .expected_error = "zui_locale: load names nl, which runtime.locales does not declare; it declares de, ja" },
    .{ .name = "locale_base_not_language", .expected_error = "zui_locale: the base de is not one of the languages en, fr" },
    .{ .name = "locale_malformed_placeholder", .expected_error = "zui_locale: en's storage_used has a malformed placeholder {share:percentage}; a type is text, int, number, percent, date, time or datetime" },
    .{ .name = "locale_unclosed_brace", .expected_error = "zui_locale: en's greeting has a { with no } at byte 14; write {{ for a brace" },
    .{ .name = "locale_unopened_brace", .expected_error = "zui_locale: en's greeting has a } with no { at byte 12; write }} for a brace" },
    .{ .name = "locale_number_option", .expected_error = "zui_locale: en's depth has {depth:number.9}; a number takes 0 to 6 fraction digits" },
    .{ .name = "locale_percent_option", .expected_error = "zui_locale: en's storage_used has {share:percent.7}; a percent takes 0 to 6 fraction digits" },
    .{ .name = "locale_text_option", .expected_error = "zui_locale: en's greeting has {name:text.5000}; a text takes 1 to 4096 bytes" },
    .{ .name = "locale_date_option", .expected_error = "zui_locale: en's opens has {day:date.long}; a date takes short or medium" },
    .{ .name = "locale_int_option", .expected_error = "zui_locale: en's unread_messages has {count:int.2}; an int takes no option" },
    .{ .name = "locale_too_many_placeholders", .expected_error = "zui_locale: en's crowded has more than 255 placeholders" },
    .{ .name = "locale_chooser_not_int", .expected_error = "zui_locale: en's unread_messages chooses its form by count, which is not one of its int placeholders" },
    .{ .name = "locale_lacks_other_form", .expected_error = "zui_locale: en's finished lacks the form other, which en's ordinal rules choose for 0" },
    .{ .name = "locale_unknown_form", .expected_error = "zui_locale: en's unread_messages has the field lots; a plural message has plural or ordinal, and the forms zero, one, two, few, many and other" },
    .{ .name = "locale_not_one_chooser", .expected_error = "zui_locale: en's unread_messages must name one chooser, by plural or ordinal" },
    .{ .name = "locale_form_not_string", .expected_error = "zui_locale: en's unread_messages has the form one, which must be a string, got comptime_int" },
    .{ .name = "locale_not_a_message", .expected_error = "zui_locale: en's window_title must be a string or a plural message, got comptime_int" },
    .{ .name = "locale_not_utf8", .expected_error = "zui_locale: en's window_title is not UTF-8" },
    .{ .name = "locale_bytes_per_locale", .expected_error = "zui_locale: runtime.bytes_per_locale must be from 1024 to 16777216, got 100" },
    .{ .name = "locale_length_factor", .expected_error = "zui_locale: runtime.length_factor must be from 1 to 8, got 9" },
    .{ .name = "locale_config_field", .expected_error = "zui_locale: the catalog's configuration has no field runtim; it takes base, languages, pseudo and runtime" },
    .{ .name = "locale_runtime_field", .expected_error = "zui_locale: runtime has no field bytes; it takes locales, bytes_per_locale and length_factor" },
    .{ .name = "locale_pseudo_declared", .expected_error = "zui_locale: pseudo declares en-XA, which languages or runtime.locales declares too" },
    .{ .name = "locale_lacks_form", .expected_error = "zui_locale: fr's unread_messages lacks the form many, which fr's cardinal rules choose for 1000000" },
    .{ .name = "locale_never_chosen_form", .expected_error = "zui_locale: en's unread_messages has the form few, which en's cardinal rules never choose" },
    .{ .name = "locale_no_cldr_data", .expected_error = "zui_locale: CLDR has no data for the locale tlh" },
    .{ .name = "assist_model_not_a_struct", .expected_error = "zui_assist: a model must be a struct type, got u8" },
    .{ .name = "assist_model_not_given_vocabulary", .expected_error = "zui_assist: checkModel takes the model contract's vocabulary, zui_assist, as its second argument, got u8" },
    .{ .name = "assist_model_missing_turn", .expected_error = "zui_assist: assist_model_missing_turn.HarbourModel does not implement the model contract: missing `zuiTurn`" },
    .{ .name = "assist_model_turn_wrong_signature", .expected_error = "zui_assist: assist_model_turn_wrong_signature.HarbourModel.zuiTurn must be fn (*assist_model_turn_wrong_signature.HarbourModel, std.Io, *const zui_assist.Conversation, zui_assist.AnswerSink) zui_assist.TurnError!void" },
    .{ .name = "assist_model_cancel_wrong_signature", .expected_error = "zui_assist: assist_model_cancel_wrong_signature.HarbourModel.zuiCancel must be fn (*assist_model_cancel_wrong_signature.HarbourModel, zui_assist.TurnId) void" },
    .{ .name = "assist_model_unknown_declaration", .expected_error = "zui: assist_model_unknown_declaration.HarbourModel declares unknown `zuiCancle`" },
    .{ .name = "assist_answer_bytes", .expected_error = "zui_assist: Config.answer_bytes must be from 4096 to 16777216, got 100" },
    .{ .name = "assist_max_model_turns", .expected_error = "zui_assist: Config.max_model_turns must be from 1 to 255, got 0" },
    .{ .name = "assist_max_refused_calls", .expected_error = "zui_assist: Config.max_refused_calls must be from 1 to 255, got 0" },
    .{ .name = "assist_journal_wrong_type", .expected_error = "zui_assist: assist_journal_wrong_type.App.zuiJournal must be fn (*assist_journal_wrong_type.App) T, where each field of the struct T is a pointer to a domain, got fn (*assist_journal_wrong_type.App) void" },
    .{ .name = "assist_journal_missing", .expected_error = "zui_assist: assist_journal_missing.App.zuiJournal must be fn (*assist_journal_missing.App) T, where each field of the struct T is a pointer to a domain, got no declaration" },
    .{ .name = "assist_journal_cannot_take", .expected_error = "zui_assist: the domain schedule is assist_journal_cannot_take.Schedule, whose field owner is *assist_journal_cannot_take.Person, which the journal cannot take; declare zuiSnapshot and zuiRestore, or keep plain data" },
    .{ .name = "assist_journal_domain_not_plain", .expected_error = "zui_assist: the domain names is []const u8, which the journal cannot take; declare zuiSnapshot and zuiRestore, or keep plain data" },
    .{ .name = "assist_journal_snapshot_without_restore", .expected_error = "zui_assist: assist_journal_snapshot_without_restore.Schedule declares zuiSnapshot but not zuiRestore, which must be fn (*assist_journal_snapshot_without_restore.Schedule, *zui_assist.SnapshotReader) zui_assist.RestoreError!void" },
    .{ .name = "assist_journal_restore_without_snapshot", .expected_error = "zui_assist: assist_journal_restore_without_snapshot.Schedule declares zuiRestore but not zuiSnapshot, which must be fn (*const assist_journal_restore_without_snapshot.Schedule, *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void" },
    .{ .name = "assist_journal_snapshot_wrong_signature", .expected_error = "zui_assist: assist_journal_snapshot_wrong_signature.Schedule.zuiSnapshot must be fn (*const assist_journal_snapshot_wrong_signature.Schedule, *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void" },
    .{ .name = "assist_journal_restore_wrong_signature", .expected_error = "zui_assist: assist_journal_restore_wrong_signature.Schedule.zuiRestore must be fn (*assist_journal_restore_wrong_signature.Schedule, *zui_assist.SnapshotReader) zui_assist.RestoreError!void" },
    .{ .name = "assist_journal_items_not_keyed", .expected_error = "zui_assist: assist_journal_items_not_keyed.VesselTable.zui_journal.items names rows, which must be an array or a bounded list of structs with a u64 key field id" },
    .{ .name = "assist_journal_untyped_options", .expected_error = "; declare it as `pub const zui_journal: zui_assist.DomainOptions(@This())`" },
    .{ .name = "assist_run_bytes", .expected_error = "zui_assist: Config.run_bytes must be from 65536 to 1073741824, got 1000" },
    .{ .name = "assist_max_run_steps", .expected_error = "zui_assist: Config.max_run_steps must be from 1 to 65535, got 0" },
    .{ .name = "assist_max_run_items", .expected_error = "zui_assist: Config.max_run_items must be from 1 to 16777216, got 0" },
    .{ .name = "assist_max_schema_entries", .expected_error = "zui_assist: Config.max_schema_entries must be from 16 to 65535, got 8" },
};

const module_graph = @import("module_graph.zig");

const ZuiModules = module_graph.Modules(&.{
    .{ .name = "zui", .root_source_file = "src/root.zig" },
    .{ .name = "zui_testing", .root_source_file = "zui_testing/zui_testing.zig", .imports = &.{"zui"} },
    .{ .name = "zui_async", .root_source_file = "zui_async/zui_async.zig", .imports = &.{"zui"}, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_app", .root_source_file = "zui_app/zui_app.zig", .imports = &.{ "zui", "zui_profile" }, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_color", .root_source_file = "zui_color/zui_color.zig", .imports = &.{"zui"} },
    .{ .name = "zui_design", .root_source_file = "zui_design/zui_design.zig", .imports = &.{ "zui", "zui_color" } },
    .{ .name = "zui_icons", .root_source_file = "zui_icons/zui_icons.zig", .imports = &.{"zui"} },
    .{ .name = "zui_curves", .root_source_file = "zui_curves/zui_curves.zig", .imports = &.{"zui"} },
    .{ .name = "zui_motion", .root_source_file = "zui_motion/zui_motion.zig", .imports = &.{"zui"}, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_tracy", .root_source_file = "zui_tracy/zui_tracy.zig", .imports = &.{"zui"}, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_clock", .root_source_file = "zui_clock/zui_clock.zig" },
    .{ .name = "zui_profile", .root_source_file = "zui_profile/zui_profile.zig", .imports = &.{ "zui", "zui_clock" }, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_stats", .root_source_file = "zui_stats/zui_stats.zig", .imports = &.{ "zui", "zui_clock" } },
    .{ .name = "zui_locale", .root_source_file = "zui_locale/zui_locale.zig", .imports = &.{"zui"} },
    .{ .name = "zui_assist", .root_source_file = "zui_assist/zui_assist.zig", .imports = &.{"zui"}, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_widgets", .root_source_file = "zui_widgets/zui_widgets.zig", .imports = &.{"zui"}, .test_imports = &.{ "zui_testing", "zui_design" } },
    .{ .name = "zui_widgets_data", .root_source_file = "zui_widgets_data/zui_widgets_data.zig", .imports = &.{ "zui", "zui_widgets", "zui_color" }, .test_imports = &.{ "zui_testing", "zui_design", "zui_color" } },
    .{ .name = "zui_widgets_views", .root_source_file = "zui_widgets_views/zui_widgets_views.zig", .imports = &.{ "zui", "zui_widgets" }, .test_imports = &.{ "zui_testing", "zui_design" } },
    .{ .name = "zui_appearance", .root_source_file = "zui_appearance/zui_appearance.zig", .imports = &.{ "zui", "zui_design", "zui_widgets", "zui_widgets_data" }, .test_imports = &.{"zui_testing"} },
    .{ .name = "zui_reflect", .root_source_file = "zui_reflect/zui_reflect.zig", .imports = &.{ "zui", "zui_widgets" }, .test_imports = &.{ "zui_testing", "zui_design" } },
    .{ .name = "zui_wire", .root_source_file = "zui_wire/zui_wire.zig", .imports = &.{"zui"}, .test_imports = &.{ "zui_testing", "zui_async", "zui_app" } },
    .{ .name = "zui_bench_scenes", .root_source_file = "bench/scenes.zig", .imports = &.{ "zui", "zui_async", "zui_locale" }, .exposed = false },
    .{ .name = "zui_debug", .root_source_file = "zui_debug/zui_debug.zig", .imports = &.{"zui"}, .test_imports = &.{ "zui_testing", "zui_async", "zui_bench_scenes" } },
});

const ModuleImportOutsideGraphFixture = module_graph.Modules(&.{
    .{ .name = "zui_fixture_lower", .root_source_file = "tests/compile_errors/module_import_outside_graph/lower.zig", .exposed = false },
    .{ .name = "zui_fixture_upper", .root_source_file = "tests/compile_errors/module_import_outside_graph/upper.zig", .exposed = false },
});

const TestedModule = struct { name: []const u8, module: *std.Build.Module };

fn testedModule(modules: ZuiModules, comptime name: []const u8) TestedModule {
    return .{ .name = name, .module = modules.get(name) };
}

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};

    const sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)") orelse false;
    const build_options = b.addOptions();
    build_options.addOption(bool, "debug", b.option(bool, "zui-debug", "Keep id names for diagnostics") orelse false);

    const modules: ZuiModules = .add(b, .{
        .target = target,
        .optimize = optimize,
        .sanitize_thread = if (sanitize_thread) true else null,
    });
    const zui_module = modules.get("zui");
    zui_module.addOptions("zui_options", build_options);

    const tracy_enabled = b.option(bool, "zui-tracy", "Link Tracy's client, so zui_tracy.Tracer traces into the Tracy profiler") orelse false;
    const tracy_options = b.addOptions();
    tracy_options.addOption(bool, "enabled", tracy_enabled);
    const tracy_module = modules.get("zui_tracy");
    tracy_module.addImport("zui_tracy_options", tracy_options.createModule());
    if (tracy_enabled) linkTracy(b, tracy_module);

    const profile_module = modules.get("zui_profile");
    const profiling = b.option(bool, "zui-profile", "Build zui_profile's collector, so zui_profile.Tracer and zone(@src()) record into a trace") orelse false;
    const stamping_commit = b.option(bool, "zui-profile-commit", "Stamp a profiled build with git's commit, which every commit then rebuilds; false for builds that only check or test it") orelse true;
    const commit: BuildCommit = if (!profiling) .not_read else if (!stamping_commit) .not_stamped else .read(b);
    profile_module.addImport("zui_profile_options", profileOptions(b, profiling, commit));

    const stats_level = b.option(StatsLevel, "zui-stats", "How much zui_stats has an application publish of each frame, for a viewer in another process to read") orelse .off;
    modules.get("zui_stats").addImport("zui_stats_options", statsOptions(b, stats_level));

    const test_step = b.step("test", "Run the unit tests and the compile-error tests, and type-check the benchmark tools");
    const unit_test_step = b.step("test-unit", "Run the unit tests, in the selected optimize mode");
    const compile_error_test_step = b.step("test-compile-errors", "Check every compile error's message, which no optimize mode changes");
    const tracy_unit_test_step = b.step("test-unit-tracy", "Run zui_tracy's unit tests alone, which is all that -Dzui-tracy changes among the unit tests");
    const bench_tools_step = b.step("check-bench-tools", "Type-check counts, bench-compare and bench-report, each in its own fixed optimize mode");
    for ([_]*std.Build.Step{ unit_test_step, compile_error_test_step, bench_tools_step }) |part| test_step.dependOn(part);
    const module_graph_tests_module = b.createModule(.{
        .root_source_file = b.path("module_graph.zig"),
        .target = target,
        .optimize = optimize,
    });
    const bench_statistics_module = b.addModule("zui_bench_statistics", .{
        .root_source_file = b.path("bench/statistics.zig"),
        .target = target,
        .optimize = optimize,
    });
    const bench_callgrind_counts_module = b.addModule("zui_bench_callgrind_counts", .{
        .root_source_file = b.path("bench/callgrind_counts.zig"),
        .target = target,
        .optimize = optimize,
    });
    const bench_report_tests_module = b.createModule(.{
        .root_source_file = b.path("bench/report.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zui_profile", .module = profile_module }},
    });
    // Each binary compiles all of zui again, so a release build of every one
    // outlasts a small CI runner, and CI runs each shard as a job of its own.
    // One thread compiles a binary, and the build starts them in random order,
    // so a long one that starts last adds all its time: the two longest, zui's
    // and zui_widgets', are apart, each beside binaries that are soon done.
    const unit_test_shards = [_][]const TestedModule{
        &.{ .{ .name = "zui", .module = zui_module }, .{ .name = "zui_bench_statistics", .module = bench_statistics_module }, .{ .name = "zui_bench_callgrind_counts", .module = bench_callgrind_counts_module }, .{ .name = "zui_bench_report", .module = bench_report_tests_module }, .{ .name = "module_graph", .module = module_graph_tests_module } },
        &.{ testedModule(modules, "zui_widgets"), testedModule(modules, "zui_widgets_views"), testedModule(modules, "zui_appearance"), testedModule(modules, "zui_reflect"), testedModule(modules, "zui_color"), testedModule(modules, "zui_icons"), testedModule(modules, "zui_clock"), testedModule(modules, "zui_locale"), testedModule(modules, "zui_stats"), testedModule(modules, "zui_assist"), .{ .name = "zui_tracy", .module = tracy_module }, .{ .name = "zui_profile", .module = profile_module } },
        &.{ testedModule(modules, "zui_testing"), testedModule(modules, "zui_app"), testedModule(modules, "zui_debug"), testedModule(modules, "zui_async"), testedModule(modules, "zui_wire"), testedModule(modules, "zui_widgets_data"), testedModule(modules, "zui_design"), testedModule(modules, "zui_curves"), testedModule(modules, "zui_motion") },
    };
    for (unit_test_shards, 1..) |shard_modules, shard_number| {
        const shard_step = b.step(
            b.fmt("test-unit-{d}", .{shard_number}),
            b.fmt("Run shard {d} of {d} of the unit tests, which CI runs as jobs of their own", .{ shard_number, unit_test_shards.len }),
        );
        unit_test_step.dependOn(shard_step);
        for (shard_modules) |tested| {
            const tested_module = tested.module;
            const module_tests = b.addTest(.{ .name = tested.name, .filters = test_filters, .root_module = tested_module, .use_llvm = if (sanitize_thread) true else null });
            const run_module_tests = b.addRunArtifact(module_tests);
            run_module_tests.setName(b.fmt("run test {s}", .{tested.name}));
            shard_step.dependOn(&run_module_tests.step);
            if (tested_module == tracy_module) tracy_unit_test_step.dependOn(&run_module_tests.step);
        }
    }

    const outside_graph_fixture: ModuleImportOutsideGraphFixture = .add(b, .{ .target = target });
    for (compile_error_cases) |case| {
        const failing_object = b.addObject(.{
            .name = case.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("tests/compile_errors/{s}.zig", .{case.name})),
                .target = target,
            }),
        });
        modules.addExposedImportsTo(failing_object.root_module);
        failing_object.root_module.addImport("zui_fixture_upper", outside_graph_fixture.get("zui_fixture_upper"));
        failing_object.expect_errors = .{ .contains = case.expected_error };
        compile_error_test_step.dependOn(&failing_object.step);
    }

    // Built only so its documentation can be emitted.
    const docs_library = b.addLibrary(.{ .name = "zui", .root_module = zui_module, .linkage = .static });
    b.addNamedLazyPath("docs", docs_library.getEmittedDocs());
    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs_library.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    b.step("docs", "Generate API documentation into zig-out/docs").dependOn(&install_docs.step);

    // Nothing requests its outputs, so it emits no files: a fast check for
    // ZLS build-on-save and cross-target CI. It instantiates zui, because
    // generic code is type-checked only once instantiated.
    const check_object = b.addObject(.{
        .name = "zui_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/instantiate.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    modules.addExposedImportsTo(check_object.root_module);
    const check_step = b.step("check", "Type-check zui for the selected target");
    check_step.dependOn(&check_object.step);
    // CI checks wasm32-freestanding too, where zui_assist must compile.
    const assist_check_object = b.addObject(.{
        .name = "zui_assist_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("zui_assist/instantiate.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    modules.addExposedImportsTo(assist_check_object.root_module);
    check_step.dependOn(&assist_check_object.step);

    const bench_zui = releaseFastZui(b, target, build_options);
    const bench_clock = optimizedClock(b, target, .ReleaseFast);
    const bench_options = b.addOptions();
    bench_options.addOption(u64, "layout_seed", b.option(u64, "bench-layout-seed", "Move every function of the benchmark by a seed-chosen offset, as bench-compare's layouts do") orelse 0);
    const bench_executable = b.addExecutable(.{
        .name = "zui-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/bench.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .imports = &.{
                .{ .name = "zui", .module = bench_zui },
                .{ .name = "zui_async", .module = releaseFastAsync(b, target, bench_zui) },
                .{ .name = "zui_testing", .module = releaseFastTesting(b, target, bench_zui) },
                .{ .name = "zui_locale", .module = releaseFastLocale(b, target, bench_zui) },
                .{ .name = "zui_profile", .module = machineProfile(b, target, .ReleaseFast, bench_zui, bench_clock) },
                .{ .name = "zui_stats", .module = releaseFastStats(b, target, bench_zui, bench_clock) },
                .{ .name = "bench_options", .module = bench_options.createModule() },
            },
        }),
    });
    b.addNamedLazyPath("zui-bench", bench_executable.getEmittedBin());
    const run_bench = b.addRunArtifact(bench_executable);
    if (b.args) |arguments| run_bench.addArgs(arguments);
    b.step("bench", "Run the benchmarks in ReleaseFast").dependOn(&run_bench.step);
    b.step("bench-install", "Install the benchmark executable, which bench-compare runs one scenario at a time").dependOn(&b.addInstallArtifact(bench_executable, .{}).step);

    // A fixed CPU model and no libc, so every runner executes the same
    // instructions; Valgrind supports every extension of x86-64-v3.
    const counts_target = b.resolveTargetQuery(.{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .abi = .none,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
    });
    const counts_zui = releaseFastZui(b, counts_target, build_options);
    const counts_executable = b.addExecutable(.{
        .name = "zui-counts",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/counts.zig"),
            .target = counts_target,
            .optimize = .ReleaseFast,
            .valgrind = true,
            .imports = &.{
                .{ .name = "zui", .module = counts_zui },
                .{ .name = "zui_async", .module = releaseFastAsync(b, counts_target, counts_zui) },
                .{ .name = "zui_locale", .module = releaseFastLocale(b, counts_target, counts_zui) },
                .{ .name = "zui_bench_callgrind_counts", .module = b.createModule(.{ .root_source_file = b.path("bench/callgrind_counts.zig"), .target = counts_target, .optimize = .ReleaseFast }) },
            },
        }),
    });
    b.addNamedLazyPath("zui-counts", counts_executable.getEmittedBin());
    const run_counts = b.addRunArtifact(counts_executable);
    if (b.args) |arguments| run_counts.addArgs(arguments);
    b.step("counts", "Count each scenario's instructions per frame under Callgrind (x86_64 Linux with Valgrind)").dependOn(&run_counts.step);
    bench_tools_step.dependOn(typeChecked(counts_executable));

    const bench_compare_executable = b.addExecutable(.{
        .name = "zui-bench-compare",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/compare.zig"),
            .target = b.graph.host,
            // Resampling the intervals after every round is slow in Debug.
            .optimize = .ReleaseSafe,
            .imports = &.{.{ .name = "zui_profile", .module = machineProfile(b, b.graph.host, .ReleaseSafe, optimizedZui(b, b.graph.host, .ReleaseSafe, build_options), optimizedClock(b, b.graph.host, .ReleaseSafe)) }},
        }),
    });
    b.addNamedLazyPath("zui-bench-compare", bench_compare_executable.getEmittedBin());
    const run_bench_compare = b.addRunArtifact(bench_compare_executable);
    run_bench_compare.addArgs(&.{ "--zig", b.graph.zig_exe, "--repository", b.pathFromRoot(".") });
    if (b.args) |arguments| run_bench_compare.addArgs(arguments);
    b.step("bench-compare", "Alternate the benchmarks of two commits, pinned to one core: -- <base> [<head>], or -- --calibrate").dependOn(&run_bench_compare.step);
    bench_tools_step.dependOn(typeChecked(bench_compare_executable));

    const bench_report_executable = b.addExecutable(.{
        .name = "zui-bench-report",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/report.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
            .imports = &.{.{ .name = "zui_profile", .module = machineProfile(b, b.graph.host, .ReleaseSafe, optimizedZui(b, b.graph.host, .ReleaseSafe, build_options), optimizedClock(b, b.graph.host, .ReleaseSafe)) }},
        }),
    });
    b.addNamedLazyPath("zui-bench-report", bench_report_executable.getEmittedBin());
    const run_bench_report = b.addRunArtifact(bench_report_executable);
    if (b.args) |arguments| run_bench_report.addArgs(arguments);
    b.step("bench-report", "Set side by side each machine's results for one commit: -- <results dir> [<commit>]").dependOn(&run_bench_report.step);
    bench_tools_step.dependOn(typeChecked(bench_report_executable));

    const zone_cost_executable = b.addExecutable(.{
        .name = "zui-profile-zone-cost",
        .root_module = b.createModule(.{
            .root_source_file = b.path("zui_profile/zone_cost.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .imports = &.{.{ .name = "zui_profile", .module = b.createModule(.{
                .root_source_file = b.path("zui_profile/zui_profile.zig"),
                .target = target,
                .optimize = .ReleaseFast,
                .imports = &.{
                    .{ .name = "zui", .module = bench_zui },
                    .{ .name = "zui_clock", .module = bench_clock },
                    .{ .name = "zui_profile_options", .module = profileOptions(b, true, .not_read) },
                },
            }) }},
        }),
    });
    b.step("profile-zone-cost", "Print what a zone of zui_profile costs, its begin and end recorded, in ReleaseFast with the collector built").dependOn(&b.addRunArtifact(zone_cost_executable).step);

    addCldrStep(b);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "module_graph.zig", "src", "tests", "bench", "zui_testing", "zui_async", "zui_widgets", "zui_widgets_data", "zui_widgets_views", "zui_appearance", "zui_reflect", "zui_tracy", "zui_clock", "zui_profile", "zui_stats", "zui_locale", "zui_assist", "zui_app", "zui_wire", "zui_debug", "zui_motion", "zui_color", "zui_design", "zui_icons", "zui_curves" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}

/// Written as a file of its own name: an options module with the same
/// contents as `zui_tracy_options` would be one file in two modules.
fn profileOptions(b: *std.Build, enabled: bool, commit: BuildCommit) *std.Build.Module {
    const options = b.addOptions();
    options.addOption(bool, "enabled", enabled);
    options.addOption([]const u8, "commit", commit.hash);
    options.addOption([]const u8, "commit_unknown_because", commit.unknown_because);
    return options.createModule();
}

const StatsLevel = enum { off, basic, detailed };

fn statsOptions(b: *std.Build, level: StatsLevel) *std.Build.Module {
    const options = b.addOptions();
    options.addOption(StatsLevel, "level", level);
    return options.createModule();
}

/// The commit a profiled run names when its `Config` names none.
const BuildCommit = struct {
    hash: []const u8 = "",
    unknown_because: []const u8 = "",

    const not_read: BuildCommit = .{ .unknown_because = "the build ran without -Dzui-profile, so it read no commit" };
    const not_stamped: BuildCommit = .{ .unknown_because = "the build ran with -Dzui-profile-commit=false, so it read no commit" };

    fn read(b: *std.Build) BuildCommit {
        var code: u8 = 0;
        const head = b.runAllowFail(&.{ "git", "rev-parse", "--short=12", "HEAD" }, &code, .ignore) catch |err| return .{ .unknown_because = switch (err) {
            error.ExitCodeFailure => "the build ran outside a git repository, or in one without a commit",
            else => "git could not be run at build time",
        } };
        const hash = std.mem.trim(u8, head, " \r\n");
        const changes = b.runAllowFail(&.{ "git", "status", "--porcelain", "--untracked-files=no" }, &code, .ignore) catch "";
        if (std.mem.trim(u8, changes, " \r\n").len > 0) return .{ .hash = b.fmt("{s}-dirty", .{hash}) };
        return .{ .hash = hash };
    }
};

fn releaseFastZui(b: *std.Build, target: std.Build.ResolvedTarget, build_options: *std.Build.Step.Options) *std.Build.Module {
    return optimizedZui(b, target, .ReleaseFast, build_options);
}

fn optimizedZui(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, build_options: *std.Build.Step.Options) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zui_options", .module = build_options.createModule() }},
    });
}

/// `zui_profile` without its collector, for the benchmark tools that read the machine through its parsers.
fn machineProfile(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, zui_module: *std.Build.Module, clock_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("zui_profile/zui_profile.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_clock", .module = clock_module },
            .{ .name = "zui_profile_options", .module = profileOptions(b, false, .not_read) },
        },
    });
}

fn optimizedClock(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return b.createModule(.{ .root_source_file = b.path("zui_clock/zui_clock.zig"), .target = target, .optimize = optimize });
}

fn releaseFastAsync(b: *std.Build, target: std.Build.ResolvedTarget, zui_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("zui_async/zui_async.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "zui", .module = zui_module }},
    });
}

fn releaseFastStats(b: *std.Build, target: std.Build.ResolvedTarget, zui_module: *std.Build.Module, clock_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("zui_stats/zui_stats.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_clock", .module = clock_module },
            .{ .name = "zui_stats_options", .module = statsOptions(b, .off) },
        },
    });
}

fn releaseFastTesting(b: *std.Build, target: std.Build.ResolvedTarget, zui_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("zui_testing/zui_testing.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "zui", .module = zui_module }},
    });
}

fn releaseFastLocale(b: *std.Build, target: std.Build.ResolvedTarget, zui_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("zui_locale/zui_locale.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "zui", .module = zui_module }},
    });
}

/// CLDR is a lazy dependency that only `zig build cldr` fetches: a build
/// cannot tell which steps it was asked for, so the step builds core again
/// with the option that asks for CLDR.
fn addCldrStep(b: *std.Build) void {
    const cldr_step = b.step("cldr", "Generate zui_locale's tables in zui_locale/cldr from the pinned CLDR release, which only this step fetches");
    if (!(b.option(bool, "zui-locale-fetch-cldr", "Fetch CLDR and generate zui_locale's tables, which zig build cldr sets") orelse false)) {
        const again = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "cldr", "-Dzui-locale-fetch-cldr" });
        again.addArgs(&.{ "--build-file", b.pathFromRoot("build.zig") });
        again.addArgs(&.{ "--cache-dir", b.cache_root.path orelse "." });
        again.addArgs(&.{ "--global-cache-dir", b.graph.global_cache_root.path orelse "." });
        cldr_step.dependOn(&again.step);
        return;
    }
    const cldr = b.lazyDependency("cldr", .{}) orelse return;
    const generator = b.addExecutable(.{
        .name = "zui-locale-cldr",
        .root_module = b.createModule(.{
            .root_source_file = b.path("zui_locale/cldr/generate.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    const generate = b.addRunArtifact(generator);
    generate.addDirectoryArg(cldr.path("."));
    generate.addArg(b.pathFromRoot("zui_locale/cldr"));
    generate.has_side_effects = true;
    cldr_step.dependOn(&generate.step);
}

fn linkTracy(b: *std.Build, tracy_module: *std.Build.Module) void {
    const tracy = b.lazyDependency("tracy", .{}) orelse return;
    const windows = tracy_module.resolved_target.?.result.os.tag == .windows;
    // With callstacks, a MinGW build's process exits with code 9 after
    // Tracy shuts down. zui's zones collect no callstacks.
    const flags: []const []const u8 = if (windows)
        &.{ "-DTRACY_ENABLE", "-DTRACY_NO_CALLSTACK" }
    else
        &.{"-DTRACY_ENABLE"};
    tracy_module.addCSourceFile(.{ .file = tracy.path("public/TracyClient.cpp"), .flags = flags });
    tracy_module.link_libcpp = true;
    if (windows) {
        for ([_][]const u8{ "ws2_32", "dbghelp", "advapi32", "user32", "secur32" }) |library| tracy_module.linkSystemLibrary(library, .{});
    }
}

/// The `zui_core` dependency's module of this name, built with the options the user gave.
pub fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_core", core_options.on(target, optimize)).module(name);
}

/// What a `check` step depends on for a program it does not run: the same
/// program analyzed in full, with no code generated and nothing linked.
pub fn typeChecked(compile: *std.Build.Step.Compile) *std.Build.Step {
    const analysis = std.Build.Step.Compile.create(compile.step.owner, .{
        .name = compile.name,
        .root_module = compile.root_module,
        .kind = compile.kind,
        .filters = compile.filters,
        .test_runner = compile.test_runner,
        .use_llvm = compile.use_llvm,
        .use_lld = compile.use_lld,
    });
    return &analysis.step;
}

/// What a `check` step depends on for tests its package's `test` runs: the
/// tests as `test` builds them where this machine runs them, so a `test` after
/// a `check` compiles nothing again, and elsewhere only `typeChecked`.
pub fn checkedAsTested(tests: *std.Build.Step.Compile) *std.Build.Step {
    const host = tests.step.owner.graph.host.result;
    const target = tests.rootModuleTarget();
    const runs_here = target.os.tag == host.os.tag and target.cpu.arch == host.cpu.arch;
    return if (runs_here) &tests.step else typeChecked(tests);
}

/// The target of a package that opens the system's libraries at run time and
/// links none: on Linux, this machine with the glibc Zig carries, unless
/// `-Dtarget` says otherwise. The system's crt1.o has a `.sframe` section from
/// GCC 16 on, which Zig's ELF linker rejects. glibc 2.34 is the first whose
/// libc has dlopen, and older than any system's that builds zui.
pub fn targetLinkingNoSystemLibrary(b: *std.Build) std.Build.ResolvedTarget {
    return b.standardTargetOptions(.{ .default_target = if (b.graph.host.result.isGnuLibC()) .{ .abi = .gnu, .glibc_version = .{ .major = 2, .minor = 34, .patch = 0 } } else .{} });
}

/// Links through LLVM and LLD on Linux, for a program that links the system's
/// libraries: Zig's ELF linker rejects GCC 16 crt1.o's `.sframe` relocations,
/// and LLD crashes the compiler unless LLVM produced the objects.
pub fn linkThroughLlvmOnLinux(compile: *std.Build.Step.Compile) void {
    if (compile.rootModuleTarget().os.tag == .linux) {
        compile.use_llvm = true;
        compile.use_lld = true;
    }
}

/// Core's options, each passed on only when given: core instantiated with other
/// options is a second `zui` module, whose types match no one else's.
pub const CoreOptions = struct {
    debug: ?bool,
    sanitize_thread: ?bool,
    tracy: ?bool,
    profile: ?bool,
    profile_commit: ?bool,

    /// Declares core's options on a package's build, so a user can give them there.
    pub fn declare(b: *std.Build) CoreOptions {
        return .{
            .debug = b.option(bool, "zui-debug", "Keep id names for diagnostics, as core does"),
            .sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)"),
            .tracy = b.option(bool, "zui-tracy", "Link Tracy's client into zui, so zui_tracy.Tracer traces into the Tracy profiler"),
            .profile = b.option(bool, "zui-profile", "Build zui_profile's collector into zui, so zui_profile.Tracer and zone(@src()) record into a trace"),
            .profile_commit = b.option(bool, "zui-profile-commit", "Stamp a profiled build with git's commit, which every commit then rebuilds; false for builds that only check or test it"),
        };
    }

    /// The arguments of `b.dependency` for a package on core, for this target and optimize mode.
    pub fn on(options: CoreOptions, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) DependencyArguments {
        return .{ .target = target, .optimize = optimize, .@"zui-debug" = options.debug, .@"zui-sanitize-thread" = options.sanitize_thread, .@"zui-tracy" = options.tracy, .@"zui-profile" = options.profile, .@"zui-profile-commit" = options.profile_commit };
    }

    /// What `on` returns: a target, an optimize mode and core's options, each null unless given.
    pub const DependencyArguments = struct {
        target: std.Build.ResolvedTarget,
        optimize: std.builtin.OptimizeMode,
        @"zui-debug": ?bool,
        @"zui-sanitize-thread": ?bool,
        @"zui-tracy": ?bool,
        @"zui-profile": ?bool,
        @"zui-profile-commit": ?bool,
    };
};
