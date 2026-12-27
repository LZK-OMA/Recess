# 窗边小鸟 · App 插画

[四页效果图](README.md)是设计参照。SwiftUI 只加载下列无字背景，页面上的文字、按钮和计时器均为独立控件。四个资源都保存在 [Window.xcassets](../../../app/Recess/Window.xcassets/)。

| 页面 | 资源文件 | 来源 |
| --- | --- | --- |
| 首页 | [WindowHome.png](../../../app/Recess/Window.xcassets/WindowHome.imageset/WindowHome.png) | 利用 AI 生成，参考 [01-home.png](01-home.png) |
| 建议确认 | [WindowPlan.png](../../../app/Recess/Window.xcassets/WindowPlan.imageset/WindowPlan.png) | 利用 AI 生成，参考 [02-recommendation.png](02-recommendation.png) |
| 休息中 | [WindowRest.png](../../../app/Recess/Window.xcassets/WindowRest.imageset/WindowRest.png) | 沿用项目原有的休息插画 |
| 结束 | [WindowReturn.png](../../../app/Recess/Window.xcassets/WindowReturn.imageset/WindowReturn.png) | 利用 AI 生成，参考 [04-return.png](04-return.png) |

首页特意在左侧保留浅色区域，避免标题与插画重叠。休息时，小鸟闭眼伏在书上，倒计时独立显示在下方。休息结束后，小鸟醒来，学习记录出现在画面中央。

[查看界面实现](../../../app/Recess/Features/) · [查看模拟器截图](../../Screenshots/)
