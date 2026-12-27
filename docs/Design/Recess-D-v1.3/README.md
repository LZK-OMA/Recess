# Recess · 窗边的五分钟

以下是四页静态设计稿，每张 852 × 1846 像素。沿用[初版](../Recess-D-v1/README.md)的小鸟、书本和橙色书签。点击页名可查看原图。R15 已更新入口、按钮文案和学习记录布局，自定义时长改为手动输入。实际交互见[产品需求](../../PRD-v1.3.md)。

| [01 首页](01-home.png) | [02 建议确认](02-recommendation.png) | [03 休息中](03-resting.png) | [04 休息结束](04-return.png) |
| --- | --- | --- | --- |
| ![首页](01-home.png) | ![分段建议和返回卡](02-recommendation.png) | ![剩余 1 分 28 秒](03-resting.png) | ![继续调试登录接口](04-return.png) |

首页可以一键开始，也能点选感受或请 AI 帮忙。后面三张展示同一次智能建议流程，略去输入和授权弹层。

- **09:41**　学生需要留在座位上照看电脑。先活动肩膀和手腕 1 分钟，再看远 2 分钟，最后静休 2 分钟。
- **09:44**　画面选取第 3 段，整轮还剩 1 分 28 秒。此时只需安静坐着，无需再点下一步。
- **09:46**　小鸟醒来。橙色书签突出学生自己留下的“继续调试登录接口”，下方保留“登录页面写好了”。

SwiftUI 页面使用[无字插画](Artwork.md)，文字、按钮和倒计时均由原生控件呈现。[R15 验收记录](../../TEST-v1.3.md)说明了实际检查过的功能。

<details>
<summary>内置图像生成工具与完整提示词</summary>

使用内置 ImageGen。每页以[上一版对应页面](../Recess-D-v1/)为参考图，实际提示词由共用部分和对应页面的补充部分组成。

### 共用部分

Use case: ui-mockup. Edit the reference into ONE production-quality Simplified Chinese iOS 18 app UI screenshot for Recess v1.3. Image 1 is the previous version of this same page, the design and artwork reference. Preserve its exquisite illustration style, icon stroke weight, fonts, brand colors and character. Tall portrait aspect exactly like the provided 852 × 1846 reference (9:19.5). All four edges are the screenshot itself. No device frame, no outer border/mat, no corner rounding of the image, no floating phone, no presentation background, no callouts. Edge to edge. Preserve the top black iPhone status bar, Dynamic Island and battery indicators, and the black home indicator at bottom. A complete screen visible at once with no clipping.
Art direction: the SAME soft, luminous, finely brushed, editorial gouache campus library window in spring, warm dappled sunlight, soft green foliage, wooden window frame, small white blossoms, blue sky, campus outside. The exact same tiny long-tailed white bird with soft peach cheek, one small orange beak and sage green wing, atop TWO sage green books with ONE orange ribbon bookmark. Feathered pale edges dissolve gracefully into the warm near-white ivory canvas. Matched set of native app screens. Dark ink forest green (#123B29) Chinese Songti display type, sharp readable PingFang SC body and SF Pro numbers, thin pine-green SF Symbol style outline icons, flat botanical-green (#296246) rounded primary button with white semibold type, light sage (#EBF1E2) accents. Clear user-first hierarchy with careful vertical rhythm, simple, calm negative space. About 20pt horizontal padding at 402pt width. Artful and refined, not ornamental. Render all Chinese accurately incl. punctuation. Only show specified UI text. No invented captions, annotations, tab bar, browser chrome, page number, extra icons, shadows, dark theme or watermark.

### 01 首页

参考图 [Image 1](../Recess-D-v1/01-home.png)

This is the NEW HOME SCREEN with one-tap rest plus intelligent recommendations. Redesign the UI below the illustrated top completely, do not copy the old controls. Status time 9:41. Exact elements top to bottom:
1. Keep italic serif "Recess" at upper left and a single outlined settings cog at upper right. Compact the original bright artwork into the top 30%–32% of the full image including the status. Retain the bird perched awake, standing at right, looking left. Left in the light sky, large editorial dark green headline in TWO lines "学累了？" then "歇一会儿吧" aligned left so it never touches the bird. No other headline.
2. Four equally sized rounded duration buttons in ONE aligned row: "1 分钟"  "3 分钟"  "5 分钟 ✓"  "更多". Only the THIRD one 5 分钟 is selected with a dark filled forest-green background, white text and a small checkmark. Other three pale sage. No huge timer on home. Single tidy conditions row beneath: line leaf icon "原位静休 · 静音" aligned left and slider icon "调整条件" chevron at right.
3. Prominent full-width solid forest-green rounded primary button with white play triangle and "开始休息". Directly beneath small centered green outline stopwatch and text "只计时". Then a subtle hairline divider.
4. Left aligned bold section title "现在感觉怎么样？" with "可跳过" right in muted ink. Under it a single unboxed row of FIVE equal-width simple thin green line icons with text directly below each, carefully aligned and airy. In order a brain "脑子累", an eye "眼睛酸", a chair "坐久了", a sleepy face "有点困", and an ellipsis "更多". All unselected.
5. Bottom portion before home indicator: one elegant, calm light-sage inset area with generous padding, no shadow. One line "说说你的情况，我帮你安排这几分钟。" Below a row: prominent green outlined rounded button with a tiny four-point sparkle "让 AI 帮我选" on left, on right an orange bookmark and green text link "给自己留句话". Both must be clearly legible and large enough to tap. No text field and no old UI from the screenshot. Top and bottom areas well balanced.

### 02 建议确认

本次标题更新使用内置 ImageGen，输入为 `f257ed6` 中的同名参考图，编辑提示词如下。

> 编辑图 1 的 Recess 手机界面，仅将插画下方的深绿色大标题替换为「给自己五分钟，休息一下」。沿用宋体、颜色、左边距和单行排版，字号略缩以完整容纳新标题。保持其他每个中文字、状态栏、图标、数字、插画、卡片、按钮、背景和整幅竖屏比例不变。原图是 852×1846 的完整界面，保留顶部和底部，不添加外框。

参考图 [Image 1](../Recess-D-v1/02-recommendation.png)

This is the NEW RECOMMENDATION CONFIRMATION page in a five minute session, a substantial layout redesign preserving this artwork. Status 9:41. Replace all old body content. Make room for a 3-step plan by condensing the painting into a shallow full-width vignette in the top 23% including status/nav. At top left a single back chevron and "修改需求". Same beloved small white bird, eyes gently closed sitting upright on books on the right, airy campus light to left. Do not repeat the old 3-minute header or old title.
Below artwork, aligned left, a stately Songti headline "给自己五分钟，休息一下" then smaller two-line context "电脑需要照看，就在座位上活动一下，再让眼睛离开屏幕。"
Next one neatly aligned conditions row, with matching icons: stopwatch "5 分钟" | chair "不离座" | mute speaker "静音".
Show the recommendation as a beautifully aligned compact THREE-STEP TIMELINE, no separate cards per step. One green line symbol per row, with a fine connecting vertical rule beside them, consistent duration column and action column:
arm stretch icon   "1 分钟"    "轻轻活动肩膀和手腕"
mountains icon     "2 分钟"    "看看窗外或远处"
leaf icon          "2 分钟"    "舒服地坐一会儿"
Below this list, on one row, the small green controls with swap symbol "换一个" on left, "这里看不到远处" at right.
Below, one soft light-sage rounded bookmark card with a small amber bookmark and heading "回来第一步", edit pencil icon upper right. Main bold action "继续调试登录接口", a smaller muted line "刚才的进度 · 登录页面写好了" and small text link "查看原话 ›". Prioritize the bold task; no other task data.
Bottom full-width rounded green button "开始休息" in white and beneath it small stopwatch "只计时" above home indicator. Fit every element within the full screenshot, ensure natural margins, ample padding and legible typography, no clipped words. Precisely three timeline rows, 1, 2, 2. No 3-minute data or 10-data text from the reference.

### 03 休息中

参考图 [Image 1](../Recess-D-v1/03-resting.png)

This is REST IN PROGRESS in the last tranquil stage of a five minute, three-step session. Status time 9:44. Keep the exact graceful sleeping bird illustration of Image 1 nestled asleep on sage books, its head to the left, one single orange beak just touching the book, keep warm sun, tree blossoms, books, ribbon, dappled light. The illustration dissolves into the ivory UI. Precise targeted UI update of the provided screen, dedicated to quiet rest.
Below the artwork on the first centered line place a small green line-art leaf followed by the stage label "原位静休" then a light narrow separator and the smaller muted green "第 3 段，共 3 段". Below that, in large very clear thin dark forest SF Pro tabular numerals, the exact remaining time "01:28" centered as the single visual focus. Directly below are two centered lines of legible PingFang Chinese "找个舒服的姿势，" and "接下来什么都不用做。" Use exquisite negative space and a generous clear gap down to the pale sage rounded pill button "提前结束" in the same position near the bottom. Only one small outlined horizontal ellipsis at the top right below system bar for secondary session options. No second timer or additional labels, no skip button for this final quiet segment, no progress ring, no next-action card, no audio, no extra widgets. Delete original text 02:48 and old subtitle exactly. Keep the breathing space of this sparse and restful native app.

### 04 休息结束

参考图 [Image 1](../Recess-D-v1/04-return.png)

This is the REST FINISHED / RETURN TO STUDY page at the end of this same five minute session. Update status clock to 9:46. Preserve the delightful design and scale of the original artwork: the same awake alert little white bird stretching its wing on two books facing left after its nap, black eye, tiny beak, spring greenery, orange bookmark. Top-left title on clear light field "休息结束了" in large forest green Songti. The rest of the page maintains the beautifully spaced design of this screen but changes the task information completely.
First content block: one soft sage inset returned-task card with curved edges, orange bookmark icon beside exact small heading "回来第一步", at upper right green outline pencil and trash icons. Prominent large bold Songti task on ONE line "继续调试登录接口". Smaller secondary line below "刚才的进度 · 登录页面写好了". Link "查看原话 ›" at lower left. Delete every trace of old wording about counts or filtering.
Below, section heading "这次休息感觉怎么样？" aligned left plus "选填" at far right. Three unselected outlined rounded controls in one balanced row, each has a green line drawing of an expressive face centered above a label: smiling "恢复了些", neutral "差不多", tired "更累".
Bottom full-width forest green rounded primary button "接着学". Last row two text links with a slender divider: stopwatch plus icon and "再歇 1 分钟" on left and "今天先到这" right. Preserve the iOS bottom home indicator. No other text, no duplicates, do not render the old count 10 or mention filtering.

</details>
