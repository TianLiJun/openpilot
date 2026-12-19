
---

## M4 (mici) 适配说明

此分支/tag（`__TAG__`）基于官方 openpilot `__VERSION__`，针对 M4/mici 硬件做了以下适配修改，其余代码与官方 `__VERSION__` 一致：

- **AGNOS boot 镜像**：`openpilot/common/hardware/comma/agnos.json` 中 boot 分区改为使用 [TianLiJun/agnos-builder](https://github.com/TianLiJun/agnos-builder) 的 `agnos-__AGNOS__-m4` Release 中的 M4 boot.img（内核包含触摸坐标反转、面板初始化序列、音频 DTS 修改），system 分区仍为官方 AGNOS __AGNOS__ 原版。
- **功放启用**：`openpilot/common/hardware/comma/hardware.py` 中 mici 不再跳过 Amplifier，按 tizi 的功放配置初始化。
- **音量参数**：`openpilot/selfdrive/ui/soundd.py` 中 mici 使用与 tizi 相同的环境噪声/音量基准。
- **相机内参**：`openpilot/common/transformations/camera.py` 中 os 相机焦距按 M4 镜头调整（主摄 1522 → 2666，鱼眼 567 → 520，均按原缩放系数）。
- **音频路由脚本**：新增 `mici-tizi-audio-agnos19.sh`，在设备上以 sudo 运行一次，将音频路由改为 TERT_MI2S 并按 tizi 配置功放；脚本同时支持 AGNOS 20.8（改 `/usr/comma/boot.sh`）和旧版 AGNOS（改 `/usr/comma/sound/sound_init.sh` 与 `amplifier.py`），运行后重启生效。
