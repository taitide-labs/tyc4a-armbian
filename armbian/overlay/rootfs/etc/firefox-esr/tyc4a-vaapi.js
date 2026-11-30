// Enable Rockchip MPP VA-API hardware video decoding on China Telecom TYC4A (RK3568)
pref("media.hardware-video-decoding.enabled", true);
pref("media.hardware-video-decoding.force-enabled", true);
pref("media.ffmpeg.vaapi.enabled", true);
pref("media.rdd-ffmpeg.enabled", true);
pref("widget.dmabuf.force-enabled", true);
// RK3568 VPU has no AV1 hardware decoder; disable AV1 so sites serve H.264/AVC.
pref("media.av1.enabled", false);
