# NES Game

纯本地、离线运行的 iOS NES 模拟器项目。

## 第一阶段目标
- 横屏游戏体验
- 从「文件」App 导入单个 .nes 游戏
- 本地游戏列表与删除
- 横屏虚拟手柄：左侧方向控制、右侧 A/B、中央 Select/Start
- 后续逐步加入 ZIP 批量导入、存档、连发、摇杆/十字键切换和金手指

## 当前状态
已接入 SwiftNES 模拟核心（MIT），支持 Mapper 0/1/2/3/4/7。当前版本实现 ROM 启动、60 FPS 画面刷新和触屏方向键/A/B/Start/Select 输入；声音输出、存档、金手指及更多 Mapper 后续完善。

## 开发环境
- Xcode 16 或更新版本
- iOS 18.0+
- Swift 5.9+（模拟核心 SwiftNES 使用 Swift 6）

## ROM 文件
本项目不内置或分发商业游戏 ROM。请导入自己合法拥有的游戏文件。
