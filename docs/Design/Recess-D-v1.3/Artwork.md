# 窗边小鸟 · App 插画

[四页效果图](README.md)是设计参照。SwiftUI 只加载下列无字背景，页面上的文字、按钮和计时器均为独立控件。四个资源都保存在 [Window.xcassets](../../../app/Recess/Window.xcassets/)。

| 页面 | 资源文件 | 来源 |
| --- | --- | --- |
| 首页 | [WindowHome.png](../../../app/Recess/Window.xcassets/WindowHome.imageset/WindowHome.png) | 内置 ImageGen，参考 [01-home.png](01-home.png) |
| 建议确认 | [WindowPlan.png](../../../app/Recess/Window.xcassets/WindowPlan.imageset/WindowPlan.png) | 内置 ImageGen，参考 [02-recommendation.png](02-recommendation.png) |
| 休息中 | [WindowRest.png](../../../app/Recess/Window.xcassets/WindowRest.imageset/WindowRest.png) | 沿用原有 [WindowRest.png](../../../assets/WindowRest.png) |
| 结束 | [WindowReturn.png](../../../app/Recess/Window.xcassets/WindowReturn.imageset/WindowReturn.png) | 内置 ImageGen，参考 [04-return.png](04-return.png) |

## 最终提示词

三次均使用内置 ImageGen，输入对应页面的一张图，关闭透明背景。下方为每次的完整提示词。

<details>
<summary>WindowHome</summary>

```text
Use case: precise-object-edit. Image 1 is a finished app screenshot. The deliverable is ONLY the horizontal illustration from its top, a pristine standalone full-bleed gouache landscape background for an iOS header. Reproduce the top illustration as faithfully as possible at high resolution. CROP the image down to its illustrated portion only. Reconstruct what was behind text and icons from surrounding sky, trees and window light. Omit ALL app elements, letters, ALL Chinese, every word, logo, symbols, numbers, system status bar, black island, arrows, gear, buttons, white phone margins and panels. No graphics or typography whatsoever. The finished image is a landscape art asset to fill its entire rectangle. Keep exactly the same window scene, beautifully feathered tiny white long-tailed bird, peach cheeks, muted green wings, ONE small orange beak, two olive sage green cloth books, single orange ribbon bookmark draped from bottom book, warm honey sunlit wooden window ledge, campus building, leafy trees, white blossoms and green leaves on a dappled branch upper right. The same precise, softly luminous, sun-kissed painterly art, delicate brushwork and highlights on feathers, subtle texture of book covers. Keep the relative scale of the illustration and fit the entire bird, both books and ribbon in frame. Soft sunny pale sky in the upper left. Make landscape aspect ratio 3:2. Target the top artwork band of reference between 'Recess' and the duration controls. OPEN EYED little bird standing on books on the RIGHT facing LEFT. Its eye at about x=69%, y=51%, tail to the right. Books only in the LOWER RIGHT, their edge at x=44% y=64%. Orange ribbon tip y=91%. Absolutely retain a large very LIGHT, airy warm near-white softly misted sky area on the LEFT upper half for our future native headline, and faint soft campus trees on the lower left, with dappled sunlight across the bottom window ledge. Right side quite colorful. No letters or interface, just beautiful painting.
```

</details>

<details>
<summary>WindowPlan</summary>

```text
Use case: precise-object-edit. Image 1 is a finished app screenshot. The deliverable is ONLY the horizontal illustration from its top, a pristine standalone full-bleed gouache landscape background for an iOS header. Reproduce the top illustration as faithfully as possible at high resolution. CROP the image down to its illustrated portion only. Reconstruct what was behind text and icons from surrounding sky, trees and window light. Omit ALL app elements, letters, ALL Chinese, every word, logo, symbols, numbers, system status bar, black island, arrows, gear, buttons, white phone margins and panels. No graphics or typography whatsoever. The finished image is a landscape art asset to fill its entire rectangle. Keep exactly the same window scene, beautifully feathered tiny white long-tailed bird, peach cheeks, muted green wings, ONE small orange beak, two olive sage green cloth books, single orange ribbon bookmark draped from bottom book, warm honey sunlit wooden window ledge, campus building, leafy trees, white blossoms and green leaves on a dappled branch upper right. The same precise, softly luminous, sun-kissed painterly art, delicate brushwork and highlights on feathers, subtle texture of book covers. Keep the relative scale of the illustration and fit the entire bird, both books and ribbon in frame. Soft sunny pale sky in the upper left. Very wide landscape 2.06:1 aspect ratio. CROP the illustration above the big green title. Bird on the right half above books sitting upright with eyes gently CLOSED facing LEFT (not lying down), beak at 56% width. The tail extends to right. Soft campus on the left, tree branch upper right. Pale light area near upper left for a future back button. Ribbon tip y=90% and enough sunny ledge below. No letters or interface, just beautiful painting.
```

</details>

<details>
<summary>WindowReturn</summary>

```text
Use case: precise-object-edit. Image 1 is a finished app screenshot. The deliverable is ONLY the horizontal illustration from its top, a pristine standalone full-bleed gouache landscape background for an iOS header. Reproduce the top illustration as faithfully as possible at high resolution. CROP the image down to its illustrated portion only. Reconstruct what was behind text and icons from surrounding sky, trees and window light. Omit ALL app elements, letters, ALL Chinese, every word, logo, symbols, numbers, system status bar, black island, arrows, gear, buttons, white phone margins and panels. No graphics or typography whatsoever. The finished image is a landscape art asset to fill its entire rectangle. Keep exactly the same window scene, beautifully feathered tiny white long-tailed bird, peach cheeks, muted green wings, ONE small orange beak, two olive sage green cloth books, single orange ribbon bookmark draped from bottom book, warm honey sunlit wooden window ledge, campus building, leafy trees, white blossoms and green leaves on a dappled branch upper right. The same precise, softly luminous, sun-kissed painterly art, delicate brushwork and highlights on feathers, subtle texture of book covers. Keep the relative scale of the illustration and fit the entire bird, both books and ribbon in frame. Soft sunny pale sky in the upper left. Landscape 1.55:1 aspect ratio. Crop to the header illustration of the reference. Reproduce that lovely exact gesture of the waking bird leaning forward on two feet with dark open eye and single small beak, stretching a wing up and long tail toward the right. Eye near x=60% y=48%, wingtip y=19%. The bird and books to the RIGHT, books lower right. Orange ribbon tip y=89%. Preserve brilliant, very pale creamy sky and low-contrast trees on the left half of frame as space for our future title, and a wash of sunlight across the ledge below. No letters or interface, just beautiful painting.
```

</details>
