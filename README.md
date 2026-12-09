# Easy-Silencers

适用于 Project Zomboid Build 42.22.2 单机。将 `EasySilencers/` 复制到 `~/Zomboid/mods/`，在游戏模组列表启用 Easy Silencers。

## 复验

在独立的调试缓存中，将 `tests/acceptance.lua` 放入一个依赖 `EasySilencers` 的测试 Mod 的 `42/media/lua/client/`，并启用 `DebugScenario.ForceLaunch`。首次启动验证制作、装卸和射击并保存，第二次启动读取该存档，验证持久化及外观。结果以 `[ES-TEST]` 写入测试缓存的 `console.txt`。
