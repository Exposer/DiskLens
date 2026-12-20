# Changelog / 更新日志

All notable changes to DiskLens are recorded here. Each entry is written in English and Chinese.
DiskLens 的所有重要改动都记录在这里,每条中英文对照。

Format follows [Keep a Changelog](https://keepachangelog.com/). `0.1.0`–`0.23.0` are the development builds that were delivered as source packages; **1.0 is the first public release**.
格式参考 [Keep a Changelog](https://keepachangelog.com/)。`0.1.0`–`0.23.0` 是开发过程中以源码包交付的版本;**1.0 是第一个公开发布的版本**。

## [Unreleased]

### Fixed / 修复
- Space-hog folders and app leftovers that are symbolic links to directories are measured through the link target, so they no longer show as 0 bytes and disappear from the list. / 占用大户目录和应用残留如果是指向目录的符号链接,现在会统计链接目标的大小,不再显示为 0 字节并从列表中消失。
- Clearing the cache now invalidates pending cache writes for every scanned folder, so a background write for another folder cannot recreate cache files after they were cleared. / 清除缓存现在会作废所有已扫描目录尚未落盘的写入,其它目录的后台写入不会在清除之后重新生成缓存文件。
- Unchecking every item on the Apps tab stays unchecked after the list reloads. / 「应用」页取消全部勾选后,列表重新加载时保持全部未勾选。
- Moving an untracked duplicate to the Trash subtracts its allocated disk size from the scan totals, matching the sizes used by the scan tree. / 把扫描树中没有单独节点的重复文件移到废纸篓时,从扫描统计中扣除它实际占用的磁盘空间,与扫描树使用的大小一致。
- The duplicate-search scope label shows the folder that was searched, even after navigating to another folder. / 重复文件查找的范围标签显示实际查找的文件夹,浏览到其它文件夹后也不会改变。

### Added / 新增
- **Run cleanup commands inside DiskLens**: space hogs that have a recommended command (Homebrew, npm, Yarn, pnpm, pip, Conda, Go, uv, Docker, iOS Simulators) now have a **Run…** button. It asks for confirmation showing the exact command and warning, runs it with your own permissions (never as administrator), shows the live output, lets you stop it, and then re-measures to show how much space was freed. Docker runs `docker system prune -f` (still without `-a`). / **在 DiskLens 里直接运行清理命令**:有推荐命令的占用大户(Homebrew、npm、Yarn、pnpm、pip、Conda、Go、uv、Docker、iOS 模拟器)现在有「运行…」按钮。点击后先确认(显示完整命令和警告),用你自己的权限运行(不会用管理员权限),实时显示输出,可以随时停止,结束后重新统计并告诉你释放了多少空间。Docker 运行的是 `docker system prune -f`(仍然不带 `-a`)。
- **Open folders from Finder**: drag a folder onto the DiskLens Dock icon, use *Open With*, or right-click a folder in Finder → Services → "Scan with DiskLens" to scan it right away. / **从 Finder 打开文件夹**:把文件夹拖到 DiskLens 的 Dock 图标上、用「打开方式」,或在 Finder 里右键文件夹 →「服务」→「用 DiskLens 扫描」,就能直接扫描它。
- **More keyboard shortcuts**: ⌘O choose folder, ⇧⌘D scan whole disk, ⇧⌘H scan home folder, ⌘R rescan, ⌘. stop scan, ⌘↑ up one level, ⌘1–⌘6 switch tabs, ⌘F search files, ⌥⌘C compare scans (new File and Go menus). / **更多快捷键**:⌘O 选择文件夹、⇧⌘D 扫描整个磁盘、⇧⌘H 扫描个人文件夹、⌘R 重新扫描、⌘. 停止扫描、⌘↑ 上一级、⌘1–⌘6 切换标签、⌘F 搜索文件、⌥⌘C 对比扫描(菜单栏新增「文件」项和「跳转」菜单)。
- Unit tests for the runnable cleanup commands (non-interactive, no sudo, Docker without `-a`), the command runner (output, exit code, missing command, closed stdin, cancel) and folder opening. / 新增清理命令(非交互、不带 sudo、Docker 不带 `-a`)、命令运行器(输出、退出码、找不到命令、输入已关闭、取消)和打开文件夹的单元测试。
- **"By last used" in the Largest tab**: besides the modified date, you can now filter and sort by when a file was last used (the newer of its last-opened time from Spotlight and its modified time), to find big files you haven't touched in months even if they were modified long ago. It checks the 5,000 largest matching files; volumes without a Spotlight index only have the modified time. / **「大文件」页新增「按最近使用」**:除了修改时间,还可以按文件最近一次被使用的时间(Spotlight 记录的打开时间和修改时间里较新的一个)筛选和排序,找出几个月没碰过的大文件,即使它们很久以前才被修改过。只检查最大的 5000 个符合条件的文件;没有 Spotlight 索引的磁盘只能看修改时间。
- **Volumes menu**: a new "Volumes" button in the toolbar lists the startup disk, internal and external drives and network volumes with their used / total space, and scans the one you pick. The list updates when you plug in or eject a drive. / **新增「磁盘」菜单**:工具栏里的「磁盘」按钮列出启动盘、内置盘、外接硬盘和网络卷及其已用 / 总容量,点哪个就扫描哪个;插拔磁盘时列表会自动更新。
- Unit tests for the last-used filter, the candidate cap, Spotlight lookups and volume classification. / 新增「最近使用」筛选、候选上限、Spotlight 查询和磁盘分类的单元测试。
- **Apps tab – uninstall with leftovers**: lists the apps in /Applications and ~/Applications with the caches, preferences, containers, logs and other data they left in `~/Library`. Leftovers are matched by exact bundle id; ones matched only by name are marked "please verify" and start unchecked; Apple's own apps are never searched. Tick what you want and add it to the Collector (it still goes to the Trash after confirmation). A running app can't be added. / **新增「应用」页——卸载时连残留一起清**:列出 /Applications 和 ~/Applications 里的应用,以及它们留在 `~/Library` 里的缓存、偏好设置、容器、日志等数据。残留按 bundle id 精确匹配;只按名字对上的会标上「请核对」、默认不勾选;苹果自带应用不查找残留。勾选后加入收集器(仍然要确认,只会移到废纸篓);正在运行的应用不能加入。
- **Disk usage trend**: DiskLens records the disk's used and available space every few hours while it runs; the new chart button next to the capacity bar shows it over 7 days / 30 days / 90 days / 1 year / all time, with the total change. / **磁盘用量趋势**:DiskLens 运行期间每隔几小时记录一次磁盘的已用和可用空间;容量条旁新增的图表按钮可以按 7 天 / 30 天 / 90 天 / 1 年 / 全部查看折线图和这段时间的总变化。
- **Scheduled scans**: in the Space Alert menu, choose to scan the last scanned folder daily or weekly while DiskLens is running (also when it only sits in the menu bar). It only starts when you aren't using the app and nothing would be lost (empty Collector, no search or cleanup in progress, not in Low Power Mode), and sends a notification with the size change when it finishes. Each scan is saved as a snapshot for Compare. / **定时扫描**:在「空间提醒」菜单里可以选择每天或每周自动扫描上次扫描的目录(DiskLens 只留在菜单栏时也会进行)。只在你没在使用 App、且不会丢失任何东西时才开始(收集器为空、没有正在进行的查找或清理、不在低电量模式),完成后发通知并写明大小变化。每次扫描都会存成快照,可在「对比扫描」里查看。
- Unit tests for leftover matching, the usage history and the scan schedule. / 新增应用残留匹配、用量历史和扫描计划的单元测试。
- **Search in the Largest tab**: type part of a file or folder name to find files (several words must all match; case and accents are ignored; searching a folder name finds the files inside it), and filter by minimum size (10 MB / 50 MB / 100 MB / 500 MB / 1 GB) on top of the existing type and age filters. / **「最大」页新增搜索**:输入文件名或文件夹名的一部分就能找文件(多个词要同时匹配;不分大小写和音标;搜文件夹名能找到里面的文件),并可在原有的类型、修改时间筛选之外再按最小大小(10 MB / 50 MB / 100 MB / 500 MB / 1 GB)筛选。
- **More space hogs**: Xcode watchOS device support, Conda, Go modules, Maven, uv, Android virtual devices, Hugging Face and Ollama models, iPhone firmware (IPSW), Mail downloads and Mail data, iCloud Drive local copies, WeChat, QQ, Slack and Discord caches. Chat and mail data are info-only and can't be added to the Collector, so you can't wipe chat history by accident. / **占用大户新增更多位置**:Xcode watchOS 设备调试文件、Conda、Go 模块、Maven、uv、Android 模拟器设备、Hugging Face 和 Ollama 模型、iPhone 固件(IPSW)、邮件下载和邮件数据、iCloud 云盘本地副本、微信、QQ、Slack 和 Discord 缓存。聊天和邮件数据只提示、不能加入收集器,避免误删聊天记录。
- Unit tests for the file search and for the hog catalog (unique ids, relative paths, info-only entries). / 新增文件搜索和占用大户目录的单元测试(id 不重复、路径是相对路径、只提示类条目不可收集)。

### Changed / 变更
- **Exporting the CSV file list no longer freezes the window**: the list (every file of 2 MB or more) is now assembled in the background from a snapshot taken on the main thread, so exporting after a whole-disk scan no longer blocks the UI for seconds. / **导出 CSV 文件清单不再卡住窗口**:清单(所有 2 MB 以上的文件)改在后台拼接,主线程只拍一份快照,整盘扫描后导出不再把界面卡住好几秒。
- **The Apps tab caches app icons**: the list no longer asks NSWorkspace for every row's icon from disk on every redraw. / **「应用」页缓存应用图标**:列表重绘时不再每一行都去磁盘上重读一遍应用图标。

### Fixed / 修复
- **Stopping a scan no longer waits out folders it has already given up**: once you stop, directories that have not been started are skipped instead of being queued as empty work, so the partial result shows up sooner. / **停止扫描不再空等已经放弃的文件夹**:点停止之后,还没开始的目录不会再排队空跑,不完整的结果会更快出来。
- **A scheduled scan counts only after it actually finishes, or after you stop it**: if another scan replaced it before it finished, DiskLens tries again later instead of waiting a full day or week. / **定时扫描只在真正完成、或被你停止之后才算做过**:如果还没跑完就被另一次扫描取代,不会就此跳过这一天或这一周,之后还会再试。
- **Deleting a file no longer replays the chart's opening animation** when that deletion steps you back to the parent folder. / **删掉文件后如果退回上级文件夹,图表不再重放一遍展开动画**。
- **Duplicate search from the whole disk skips system folders even when they appear as `/System/Volumes/Data/…`**. / **从整盘查找重复文件时,系统目录即使显示成 `/System/Volumes/Data/…` 也会跳过**。
- **The last lines of a cleanup command are no longer dropped** when the command exits while output is still being read. / **清理命令结束时,最后一段输出不再丢失**。
- **Space-hog sizes update after a cleanup when that folder is a symlink** (Yarn, pnpm and similar). / **占用大户的目录是符号链接时(Yarn、pnpm 等),清理之后大小也会更新**。
- **The Volumes menu's "used" space no longer counts purgeable space**, so it matches the capacity bar. Negative capacity readings show as zero instead of a nonsense size. / **「磁盘」菜单里的已用空间不再把可清除空间算进去**,和容量条一致。容量读数若是负数,会显示成 0,而不是一串没有意义的大小。
- **The usage trend stays in time order** if the clock was set backwards, and a sample that failed to save is tried again instead of being skipped for several hours. / **系统时间被往回改之后,用量趋势仍按时间先后排列**;没能写上磁盘的采样会再试,而不是接下来几小时都不再记。
- **Dates no longer get scrambled when formatted from more than one thread at once.** / **多个线程同时格式化日期时,不再出现错乱的日期**。
- **The Finder service error follows the app language** ("DiskLens can only scan folders."). / **Finder「服务」在选中的不是文件夹时报的错,会跟随界面语言**。
- Breadcrumbs with a very deep path are built without repeatedly shifting the whole trail. / 路径特别深时,面包屑不再每次都把整条路径来回搬移。
- Unit tests for the Data-volume system-folder check, volume used/purgeable math, trend ordering, negative menu-bar sizes, and cleanup output that ends in multi-byte text. / 新增测试:Data 卷上的系统目录判断、磁盘菜单的已用/可清除计算、趋势图时间顺序、菜单栏负数大小,以及以多字节文字结尾的清理命令输出。
- **"Clear Cache" no longer wipes the disk usage trend**: it deleted DiskLens's whole data folder, so the months of history behind the trend chart disappeared along with the saved scans. It now removes only the saved scans and Compare snapshots, and the trend data is no longer counted in the "Clear Cache (xx MB)" size. / **「清除缓存」不再清空磁盘用量趋势**:以前它会删掉 DiskLens 的整个数据文件夹,趋势图背后积累的历史记录也跟着一起没了。现在只删已保存的扫描结果和「对比」快照,「清除缓存 (xx MB)」的大小里也不再算上趋势数据。
- **Cleanup command output no longer shows garbled characters**: Chinese (or any multi-byte) text that happened to be split between two reads of the command's output turned into "�". The pieces are now joined correctly; very long output is also trimmed less often, so the output window stays responsive. / **清理命令的输出不再出现乱码**:命令输出里的中文(或其它多字节字符)如果正好被分在两次读取之间,会变成「�」。现在会正确拼接;输出特别长时也不再每来一段就整体重算长度,输出窗口更流畅。
- **Apps tab reloads after an uninstall even if a reload was already running**: a refresh requested while the list was still being measured was dropped, so an app you had just moved to the Trash stayed in the list. The request is now queued and runs when the current one finishes; the list also no longer checks the running apps once per row on every redraw. / **卸载应用后,即使列表正在统计,「应用」页也会刷新**:列表还在统计大小时再来的刷新请求会被丢掉,刚移进废纸篓的应用还留在列表里。现在会排队,等当前这一轮结束后再查一次;列表重绘时也不再为每一行各查一遍「是否在运行」。
- **Scan fallback no longer hides unreadable folders**: on volumes that don't support fast directory reads (some network and exFAT drives), a folder that couldn't be listed was silently counted as empty. Permission-denied folders are now counted in the banner at the top, and other read errors show the "results may be incomplete" warning. / **扫描的回退路径不再悄悄漏掉读不了的文件夹**:在不支持快速读目录的磁盘(部分网络盘、exFAT 外接盘)上,列不出来的文件夹以前被静默当成空的。现在没权限的文件夹会计入顶部提示条,其它读取错误会提示「结果可能不完整」。
- Unit tests for the cache clearing, multi-byte output joining and fallback listing errors. / 新增清除缓存、多字节输出拼接和回退列目录错误分类的单元测试。
- Build fix for the two issues found by the Mac build (the release above): the duplicate-status reset assigned `nil` to a `String`, and the app-list reload's new return value triggered an unused-result warning. / 修复 Mac 编译报出的两处问题(上一版发布):查重状态重置把 `nil` 赋给了 `String`,应用页重新列出的新返回值触发了未使用返回值警告。
- **Apps tab keeps your ticks when the list reloads**: cleaning up an app's leftovers or pressing the refresh button used to rebuild the app list and reset every tick back to the defaults — a tick you added or unticked was lost. Your tick / untick decisions now survive a reload; only newly appeared apps start with the default ticks. / **「应用」页刷新后保留你的勾选**:清理应用残留或点刷新按钮后,应用列表会重新列出,以前每次都会把所有勾选重置回默认——你勾上或取消过的就丢了。现在你的勾选决定会保留,只有新出现的应用才用默认勾选。
- **Releasing memory after the window is hidden also clears the duplicate search**: the duplicate-result groups hold node references from the scan tree and survived the release; after reopening the window they could offer to trash files according to a tree that no longer existed. Releasing now clears the duplicate results too, and the derived lists (largest files, type stats) are recomputed from the reloaded scan. / **窗口隐藏后释放内存时也会清掉查重结果**:重复文件的分组保存着扫描树的节点引用,释放后仍然留着;重新打开窗口后可能按一棵已经不存在树去「保留」文件。现在释放时一并清掉查重结果,派生列表(最大文件、类型统计)会从重新载入的扫描里算出来。
- **"Stop" now really stops a cleanup command**: stopping used to end only the shell, so tools like Homebrew or Docker kept running in the background and the output window stayed on "Running". It now ends the command and everything it started, and no longer waits on a stuck output pipe. / **「停止」现在真的能停掉清理命令**:以前只结束了外层 shell,Homebrew、Docker 这类命令启动的子进程还在后台继续跑,输出窗口也一直停在「运行中」。现在会连同它启动的所有进程一起结束,也不再卡在等输出上。
- **Scheduled scans no longer keep the whole scan in memory**: when a scheduled scan finished while the window was hidden, the scan result stayed in memory until you reopened the window. The usual "release memory after the window has been hidden" timer now restarts after such a scan. / **定时扫描完成后不再一直占着内存**:窗口隐藏时完成的定时扫描,结果会一直留在内存里直到你再打开窗口。现在扫描完成后会重新开始「窗口隐藏后释放内存」的计时。
- **Uninstalling an app no longer pre-ticks a sibling app's launch agents and containers**: for example `com.google.Chrome.canary.plist` was ticked when uninstalling Chrome. Launch agents and group containers are now matched exactly (or by Apple team id); looser matches are marked "Partial match — please verify" and start unchecked. An app installed in two places no longer lists the same leftovers twice. / **卸载应用时不再默认勾选兄弟应用的登录项和共享容器**:比如卸载 Chrome 时会把 `com.google.Chrome.canary.plist` 也勾上。现在登录项和共享容器只有精确匹配(或带 Apple 团队 ID)才默认勾选,较宽的匹配会标上「匹配不够精确,请核对」、默认不勾选。同一个应用装了两份时,也不再重复列出同样的残留。
- **"By last used" no longer repeats Spotlight lookups**: typing in the search box while lookups were still running started another full round for every keystroke. Files already being looked up are now skipped. / **「按最近使用」不再重复查询 Spotlight**:查询还没结束时在搜索框里打字,每敲一个字都会再启动一整轮查询。现在已经在查的文件会被跳过。
- **Protected folders no longer pop up a "Permission denied" read error**: a folder that opens but can't be listed (for example under `/Library/Caches`) is now counted with the other unreadable folders in the banner at the top, instead of showing an "Operation Failed" alert. / **受保护的文件夹不再弹出「Permission denied」读取错误**:能打开但读不了内容的文件夹(比如 `/Library/Caches` 下的某些目录)现在和其它无法读取的文件夹一起计入顶部的提示条,不再弹出「操作失败」窗口。
- **Scanning the whole disk no longer fails with "corrupt directory record" and shows 0 KB**: the new record-length check required every entry to be as long as a file's, but folders have shorter records, so every folder was treated as corrupt and the scan came back empty. / **扫描整个磁盘不再报「目录记录损坏」、结果也不再是 0 KB**:新加的记录长度校验要求每一项都和文件记录一样长,而文件夹的记录更短,于是每个文件夹都被当成损坏,扫描结果是空的。
- **A collected old scan root can no longer trash a rebuilt folder**: after rescanning the same folder, the previous scan's root left in the Collector was still treated as valid and could move the new folder at that path to the Trash. Old roots are now invalidated when a scan is replaced or memory is released. / **收集器里残留的旧扫描根不再能删掉重建的文件夹**:重新扫描同一个文件夹后,收集器里留着的上一次扫描的根仍被当成有效项目,可能把该路径上新建的文件夹移进废纸篓。现在换掉扫描结果或释放内存时,旧根会被标记失效。
- **The "results may be incomplete" warning no longer has an English-only clause**: the technical detail now shows only the path and system error, so it reads the same in both languages. / **「结果可能不完整」的提示不再夹着一段纯英文**:技术细节现在只显示路径和系统错误信息,中英文界面一致。
- **Short or corrupt directory records no longer read past the buffer**: the two file-specific fields at the end of a scan record (link count, allocated size) were read without checking they fit inside the record, so a record sitting at the very end of the read buffer could read up to 12 bytes of neighbouring memory. They are now bounds-checked (defaults are used when absent), the record parser was extracted so it can be tested, and it got a regression test covering short, full, corrupt and multi-record buffers. / **目录记录短小或损坏时不再读出缓冲区之外**:扫描记录末尾的两个文件专属字段(链接数、占用大小)以前不检查是否在记录内就直接读,记录恰好贴在读取缓冲区末尾时可能越界读 12 字节。现在先检查再读(装不下就用默认值),记录解析器拆出来可以直接测试,并补了覆盖短记录、完整记录、损坏记录和多记录一批的回归测试。
- **The "last used" spinner no longer sticks after leaving the Largest tab**: the loading flag stayed on when the tab was left or the scan was replaced, so the spinner could show while nothing was being looked up. / **「最近使用」的转圈不再在离开「大文件」页后残留**:离开这一页时加载标记没有清掉,可能在什么都没查的时候还显示转圈。

## [1.3] - 2026-12-09

### Added / 新增
- Unit tests for the Collector (batch collecting, nested items, "keep one copy"). / 新增收集器的单元测试(批量收集、嵌套项、「保留一份」)。
- Unit test for the menu bar's compact size format. / 新增菜单栏短格式大小的单元测试。
- Unit tests for the Compare "Other" row and for the duplicate search's "Stopping…" status. / 新增「对比」里「其他」一行和查重「正在停止…」状态的单元测试。
- Unit test for keeping a collected Space Hog's size in sync. / 新增收集器中占用大户大小同步的单元测试。

### Fixed / 修复
- **Scanning no longer risks hanging**: the new limit on parallel directory tasks kept a slot reserved while a folder waited for its subfolders, so scanning a wide tree (for example a home folder) could deadlock. A slot is now only held while a folder is actually being listed. Read errors other than permission (for example too many open files) are also reported now. The Docker note now says plain `docker system prune` also removes stopped containers. / **扫描不再可能卡死**:新加的并行目录任务上限在文件夹等待子文件夹时一直占着名额,扫描很宽的目录树(比如整个用户文件夹)可能死锁。现在只在真正列目录的时候占用名额。权限以外的读取错误(比如打开的文件太多)也会提示。Docker 提示也说明了单独的 `docker system prune` 同样会删除已停止的容器。
- **`make_app.sh` and the pre-commit hook are executable again**: both had lost their executable bit, so `./make_app.sh` failed with "permission denied" and the changelog hook did not run. / **`make_app.sh` 和 pre-commit 钩子恢复了可执行权限**:两者丢了可执行位,导致 `./make_app.sh` 报 "permission denied"、更新日志检查钩子也不会运行。
- **"Small items" can no longer delete a whole folder**: the "Small items" roll-up used its folder's path, so deleting it would have moved the entire folder to the Trash. It is now refused with a message telling you to delete its folder instead. / **「小文件」汇总不再能删掉整个文件夹**:「小文件」汇总用的就是它所在文件夹的路径,删它会把整个文件夹都移进废纸篓。现在会被拒绝,并提示你改删它所在的文件夹。
- **Items removed from the scan results can no longer delete a rebuilt file**: an item that was already removed from the tree (or left over from an older scan) kept a path that looked valid, so deleting it could remove a new, unrelated file created at the same path. Such items are now refused with a message asking you to rescan. / **已从扫描结果里摘除的项目不再能删掉重建的文件**:已经从树里摘除(或上一次扫描遗留)的项目还留着一条看起来有效的路径,删它可能把原路径上新建的、无关文件也删掉。现在这类项目会被拒绝,并提示重新扫描。
- **A damaged directory listing no longer risks a crash, and read errors are now reported**: directory records from a damaged or unusual file system are now checked for length and name bounds before parsing, and a read error (for example an I/O error) now shows a warning that the results may be incomplete instead of silently counting too little. / **损坏的目录列表不再有崩溃风险,读取出错时也会提示**:损坏或特殊文件系统的目录记录现在会先校验长度和名字范围再解析;读取出错(比如 I/O 错误)时也会提示结果可能不完整,不再悄悄少算。
- **Scanning many folders at once no longer runs out of file descriptors**: parallel scanning is now limited to 32 directory tasks at a time, so a folder tree with thousands of subfolders can no longer exhaust file descriptors and silently undercount. / **同时扫描很多文件夹时不再耗尽文件描述符**:并行扫描现在最多同时进行 32 个目录任务,几千个子目录的文件夹树也不会再耗尽文件描述符、悄悄少算。
- **Duplicate finder no longer follows directory symlinks**: a symlinked folder used to be walked into, which could leave the search scope, enter another volume, or loop forever on a circular link. It is now skipped, like the scanner already did. / **重复文件查找不再跟随目录符号链接**:以前会走进符号链接指向的文件夹,可能超出查找范围、进入其它卷,循环链接时还可能一直转下去。现在会跳过,和扫描器一致。
- **Docker cleanup no longer suggests `docker system prune -a`**: the recommended command is now `docker system prune` (which only removes dangling images), with an explicit warning that adding `-a` deletes all unused images, containers, networks and build cache. The warning is also shown in the exported report. / **Docker 清理不再推荐 `docker system prune -a`**:推荐的命令现在是 `docker system prune`(只删悬空镜像),并明确警告加 `-a` 会删除所有未使用的镜像、容器、网络和构建缓存。导出的报告里也会显示这条警告。
- **Scanning an app bundle directly no longer mislabels everything**: choosing a `.app` bundle with "Choose Folder…" counted the files inside it by their own extensions (video, code, …) instead of as "Applications", so the type totals disagreed with the chart. / **直接扫描应用包不再把内容分错类**:用「选择文件夹…」选中一个 `.app` 时,里面的文件以前按自己的扩展名分类(视频、代码……),而不是算作「应用程序」,类型汇总和图表对不上。
- **The menu bar no longer shows "0 GB" when less than ~500 MB is free**: it now switches to MB (and KB) below 1 GB. / **磁盘可用空间不足约 500 MB 时菜单栏不再显示 "0 GB"**:现在小于 1 GB 时改用 MB(和 KB)显示。
- **Duplicate finder no longer offers files from dependency folders**: virtual environments and dependency / build folders (`.venv`, `site-packages`, `Pods`, `.gradle`, `.cargo`, `DerivedData`…) and system folders (`/System`, `/Library`, `/usr`, `/opt`…) are skipped, because identical files there are almost always deliberate copies and "Keep the oldest of each" would break the other projects. / **重复文件查找不再列出依赖目录里的文件**:虚拟环境、依赖和构建目录(`.venv`、`site-packages`、`Pods`、`.gradle`、`.cargo`、`DerivedData` 等)以及系统目录(`/System`、`/Library`、`/usr`、`/opt` 等)不再参与查找——那里的相同文件几乎都是故意各存一份的,「保留最早的」会把其它项目弄坏。
- **"Keep the oldest of each" no longer freezes the app on long lists**: adding thousands of files to the Collector used to recompute the whole Collector for every file; it is now done in one batch, and the "already in the Collector" check no longer slows down as the Collector grows. / **「每组保留最早的」在大列表上不再卡死**:以前往收集器里加几千个文件时,每加一个就要重算整个收集器;现在一次批量完成,「是否已在收集器里」的判断也不再随收集器变大而变慢。
- **Window no longer comes back empty after memory was released**: if the window reappeared any way other than the Dock or menu bar (for example from the Window menu), the saved scan was not reloaded and you saw a blank window. It is reloaded whenever the window becomes active. / **内存释放后窗口不再空白**:窗口如果不是从 Dock 或菜单栏、而是从别的途径(比如「窗口」菜单)重新出现,以前不会重新载入已保存的扫描结果,看到的是一个空窗口。现在只要窗口变为活动窗口就会重新载入。
- **Failed cache saves are no longer silent**: if the scan result can't be written to disk (typically because the disk is nearly full), you now get a warning, and the scan is kept in memory instead of being released and reloaded from older, pre-cleanup data. / **缓存保存失败不再悄无声息**:扫描结果写不进磁盘(通常是磁盘快满了)时会给出提示,并且不会再把内存里的结果释放后改从清理前的旧缓存载入。
- **Trashing many collected items no longer freezes the app**: moving thousands of items to the Trash (for example after "Keep the oldest of each") re-scanned the whole Collector once per item; it is now cleaned up in a single pass. / **移到废纸篓时不再卡住**:一次移走几千个收集项(比如「每组保留最早的」之后)时,以前每移走一项都要把整个收集器重新扫一遍;现在一次完成清理。
- **The Collector stays responsive with thousands of items**: its chips are now created as you scroll, instead of all being rebuilt on every redraw. / **收集器里有几千项时依然流畅**:收集器的小标签改为滚动时按需创建,不再每次重绘都全部重建。
- **The cache is no longer marked up to date while a newer cleanup is still being written**: a scan that finished during a cleanup could mark the saved result as in sync before the cleaned-up result reached the disk, so after the memory was released the pre-cleanup numbers could come back. / **写盘期间又清理过时,缓存不再误判为已同步**:扫描结束时如果正在清理,保存的结果可能在清理后的版本写入磁盘之前就被标记为已同步;之后内存释放再载入时,可能带回清理前的旧数字。
- **Compare, duplicate search and CSV export handle edge cases safely**: changes made only by small files now appear in Compare, excluded folders stay excluded when selected directly, starting a new scan cancels duplicate results from the old scope, formula-like CSV names remain plain text even after leading whitespace, rapid scans keep distinct history snapshots, and an older cache write can no longer overwrite a newer result. / **对比、重复文件查找和 CSV 导出在边界情况下也保持准确安全**:只有小文件变化时「对比」现在也会显示;直接选中被排除的目录仍会跳过;开始新扫描会清除旧范围的重复结果;带前导空白的公式样式文件名在 CSV 中也会作为纯文本;快速连续扫描会分别保留历史快照;旧缓存写入也不会再覆盖新结果。
- **Clear Cache no longer races with a background cache write**: clearing the cache while a scan result was still being written could let that write recreate the just-deleted files (or be deleted mid-write), and a superseded scan's late progress updates could briefly overwrite the new scan's numbers; stale cache-size measurements could also show the pre-clear size. In-flight writes are now invalidated before clearing, and late results from replaced scans/measurements are discarded. The Collector's cached paths are also validated against the actual item, so a recycled node address can no longer be mistaken for a previously collected item. / **清除缓存不再与后台写盘竞态**:扫描结果还在写入时清除缓存,那次写入可能把刚删掉的文件重新写出来(或写到一半被删掉);已被取代的旧扫描晚到的进度更新也可能短暂覆盖新扫描的数字;过期的缓存大小统计还可能盖过清除后的新数字。现在清除前先作废在途写入,被取代的扫描/统计的晚到结果也直接丢弃。收集器的路径缓存还会与实际的项做校验,节点地址被回收复用时不会再被误认成之前收集的项。

- **Space Hogs are measured once, not twice, when you open the tab**: switching to the tab started a measurement and the list then queued a second full pass (including all of `~/Library/Caches`). / **打开「占用大户」时只统计一遍**:以前切到这一页会先开始统计,列表出现时又排队再完整统计一遍(包括整个 `~/Library/Caches`)。
- **Stopping a duplicate search keeps showing "Stopping…"**: the progress text used to jump back to the old numbers a moment after you clicked Stop. / **停止查找重复文件时会一直显示「正在停止…」**:以前点了停止之后,进度文字马上又跳回旧的数字。
- **The menu bar shows "1.0 TB" instead of "1000 GB"** when between 999.5 GB and 1 TB is available. / **可用空间在 999.5 GB 到 1 TB 之间时,菜单栏显示 "1.0 TB" 而不是 "1000 GB"**。
- **Compare's "Other (small items)" row shows the right sizes**: its before/after sizes used to include unchanged folders next to it (e.g. "50 GB → 50 GB" for a few MB of small files); now they are only the small files themselves. / **「对比」里「其他(小文件)」一行的大小正确了**:以前它的前后大小把旁边没变化的文件夹也算了进去(几 MB 小文件显示成「50 GB → 50 GB」),现在只算小文件本身。
- **Trashing a folder that contains the scanned folder empties the results**: for example, after scanning `~/Library/Caches/Homebrew` and trashing "App Caches" from Space Hogs, the deleted files stayed on screen and were saved to the cache. / **移走包含扫描目录的上级文件夹后,结果会清空**:例如扫描了 `~/Library/Caches/Homebrew` 后在「占用大户」里清理「应用缓存」,以前已删除的内容仍显示在界面上,还会被存进缓存。
- **No more empty "0 files" rows in the extension list** after trashing a duplicate or hog that wasn't in the scan tree. / **移走不在扫描树里的重复文件或占用大户后,扩展名列表不再留下「0 个文件」的空行**。
- **Launching at login stays out of the Dock**: DiskLens starts quietly in the menu bar at login, but the Dock icon came back as soon as any setting was saved (for example when the low-space notification was sent), while the window stayed hidden. / **开机启动后不再自己出现在 Dock 里**:开机时 DiskLens 只在菜单栏里安静启动,但以前只要保存了任何一项设置(比如发出空间不足通知时),Dock 图标就会重新出现,而窗口仍是隐藏的。
- **Space Hogs in the Collector show their current size**: after you cleaned part of a hog that was already in the Collector, its chip and the Collector total kept the old size; they now update when the hogs are re-measured. / **收集器里的占用大户显示最新大小**:已放进收集器的占用大户被清理掉一部分后,以前标签和收集器合计仍是旧大小;现在重新统计后会同步更新。
- **"Add all safe items to Collector" adds them in one step** instead of rebuilding the Collector once per item. / **「全部可清理加入收集器」一次完成**,不再每加一项就重建一次收集器。

## [1.2] - 2026-11-14

### Added / 新增
- `docs/release-notes-v1.2.md`: the bilingual release notes for 1.2. / 新增 `docs/release-notes-v1.2.md`:1.2 的中英文发布说明。
- `docs/release-notes-v1.1.md`: the bilingual release notes for 1.1. / 新增 `docs/release-notes-v1.1.md`:1.1 的中英文发布说明。
- **Unit tests** for the pure logic (treemap and ring layout, Compare, low-space thresholds, CSV export, the cache format, item paths). Run `swift test`; the packaging script does not build them. / 为纯逻辑加了**单元测试**(方块图和环形图布局、对比、空间不足阈值、CSV 导出、缓存格式、项目路径)。运行 `swift test`;打包脚本不会编译它们。

### Changed / 变更
- **Status colors follow the theme**: warning (orange), bad / grew (red) and good / shrank (green) in the banners, the Compare window, the Big files age marker, the duplicate finder and the menu bar are now tuned per color theme, so they read clearly on the Paper / Calm beige and the dark themes instead of using the same fixed system colors everywhere. The Original theme still uses the system colors. / **状态色跟随主题**:提示条、对比窗口、大文件的「很久没改」标记、重复文件查找和菜单栏里的警告(橙)、危险 / 增加(红)、正常 / 减少(绿)现在按配色主题分别调过,在「纸张」「柔和」的米色背景和深色主题上都看得清,不再到处用同一组固定的系统颜色。「原始」主题仍使用系统颜色。
- **The window redraws without touching the disk**: the status bar used to list the cache folder and query the disk's capacity three times on every redraw (for example each time the mouse moved over a row, and several times a second during a scan). The cache size is now measured in the background only when it can change, and the capacity bar uses the shared disk monitor. The capacity figures refresh about every 15 seconds instead of every 5. / **界面重绘时不再读磁盘**:以前状态栏每重绘一次(比如鼠标每移过一行、扫描时每秒好几次),都会把缓存目录列三遍、把磁盘容量查三遍。现在缓存大小只在可能变化时才在后台统计,容量条改用全局共用的磁盘监控。容量数字改为约每 15 秒刷新一次(以前是 5 秒)。
- **Saved scans take far less disk space**: the latest result and the history snapshots (up to 8 per folder) are now compressed. Files saved by earlier versions are still read. / **保存的扫描结果占用的磁盘空间小得多**:最新结果和历史快照(每个文件夹最多 8 份)现在压缩后再保存;旧版本保存的文件仍然能读。
- **Space Hogs no longer re-measures everything after each cleanup**: only the locations that overlap what you just moved to the Trash are measured again. A refresh requested while one is running is no longer dropped, so the list does not get stuck on old numbers. / **清理之后不再把所有占用大户重新统计一遍**:只重新统计和刚移进废纸篓的东西有重叠的位置。统计进行中又来的刷新请求不再被丢掉,列表不会停在旧数字上。
- **The permission warning also shows for saved results**: if some folders could not be read when the scan was made, results loaded from the cache now say so too (totals are underestimated). / **从缓存载入的结果也会显示权限提示**:扫描时有目录因权限不足没读到的话,下次从缓存载入也会提醒(总大小偏小)。
- **Lists stay sorted by size after a cleanup**: a folder that got smaller moves to its new place among its siblings. / **清理之后列表仍按大小排序**:变小了的文件夹会移到它在同级里的新位置。
- **Smoother Tree list**: the rows are no longer rebuilt every time the mouse moves over them, which was sluggish with a very large folder expanded. / **树形列表更流畅**:鼠标移过时不再每次重建所有行;以前展开很大的文件夹时会卡。
- Scanning, the duplicate search and the Space Hogs measurement no longer slow each other down when they run at the same time. / 扫描、重复文件查找和占用大户统计同时进行时,不再互相拖慢。
- `make_app.sh` keeps the previous `DiskLens.app` until the new one is built and signed (a signing failure used to leave you with no app), and the version number is defined in one place. / `make_app.sh` 等新包编译、签名都成功后才替换旧的 `DiskLens.app`(以前签名失败时连旧包都没了);版本号只在一处定义。

### Fixed / 修复
- **Duplicate finder could report files with different content as duplicates**: a read error was treated like the end of the file, so two same-sized files that both failed to read got the same hash. Any read error, or a file whose size changed during the comparison, now excludes that file. Cloud files that are not downloaded (iCloud *Optimize Storage*, online-only Dropbox / OneDrive files) are skipped instead of being downloaded just to be compared. / **重复文件查找可能把内容不同的文件判成重复**:以前读取出错被当成读到了文件结尾,两个大小相同、都读不出来的文件会得到同样的哈希。现在只要读取出错,或者文件在比对期间大小变了,这个文件就不参与比对。还没下载到本地的云文件(iCloud「优化储存空间」、Dropbox / OneDrive 的在线文件)会被跳过,不再为了比对把它们下载回来。
- **Dragging text from another app onto the Collector could add an unrelated item**: the row you last dragged but did not drop was collected. The Collector now only accepts a row dragged from DiskLens's own list, and a drag ends as soon as it is dropped anywhere. / **从别的应用往收集器里拖文字,可能把不相干的项目加进去**:被加进去的是你上一次拖过但没放下的那一行。现在收集器只接受从 DiskLens 自己列表里拖出来的行,而且每次拖拽放下后就结束。
- **Items left over from a previous scan can no longer be collected or moved to the Trash**: after a rescan, an item that was still referenced lost track of its folder and could resolve to a same-named item in the app's working directory. Such items are now refused with a message asking you to rescan. / **上一次扫描遗留的项目不能再被收集或移进废纸篓**:重新扫描后,仍被引用的旧项目已经不知道自己在哪个文件夹里,路径可能被解析成程序工作目录下的同名项目。现在这类项目会被拒绝,并提示重新扫描。
- **Scanning volumes that are not APFS could read wrong sizes**: on file systems that do not return every attribute (exFAT external disks, SMB / NFS network volumes) the directory listing was parsed out of alignment, giving garbage types and sizes. / **扫描非 APFS 的卷时可能读到错误的大小**:在不返回全部属性的文件系统上(exFAT 外接盘、SMB / NFS 网络卷),目录列表的解析会错位,类型和大小读成垃圾值。
- **A failed "Launch at login" now tells you why**: the checkbox used to just flip back. The reason is shown, with a pointer to adding DiskLens under Login Items by hand. / **「开机时自动启动」失败时会说明原因**:以前只是开关自己弹回去。现在会显示原因,并提示可以到「登录项」里手动添加。

## [1.1] - 2026-11-07

### Added / 新增
- **Permission warning after a scan**: if some folders couldn't be read because of missing permissions (usually Full Disk Access), a banner says how many, with buttons to open the settings and to rescan; hover it to see example paths. Before, those folders silently counted as 0 bytes and the totals came out too small. / **扫描后的权限警告**:如果有目录因为权限不足(通常是没有「完全磁盘访问权限」)没能读取,会弹出提示条说明有多少个,并提供「打开设置」和「重新扫描」按钮,悬停可以看到示例路径。以前这些目录会被悄悄算成 0 字节,总大小因此偏小。
- `docs/release-notes-v1.0.md`: the bilingual release notes for 1.0, so the GitHub release can be created with `gh release create v1.0 --notes-file docs/release-notes-v1.0.md`. / 新增 `docs/release-notes-v1.0.md`:1.0 的中英文发布说明,可以用 `gh release create v1.0 --notes-file docs/release-notes-v1.0.md` 创建 GitHub Release。

### Changed / 变更
- The 1.0 release notes now describe the prebuilt `DiskLens-1.0-macos-arm64.zip` download (Apple Silicon, signed with the author's certificate, not notarized) next to the build-from-source steps. / 1.0 的发布说明现在介绍预编译的 `DiskLens-1.0-macos-arm64.zip` 下载(Apple 芯片,用作者的证书签名,未公证),并保留从源码编译的步骤。
- The app version is now 1.1 (`make_app.sh`). / 应用版本号改为 1.1(`make_app.sh`)。
- `.gitignore` now ignores `*.zip`, so a release package in the repo root can't be committed by accident. / `.gitignore` 现在会忽略 `*.zip`,放在仓库根目录的发布包不会被误提交。
- **Smoother scrolling and hovering in file lists**: the "is it in the Collector" check no longer rebuilds and normalizes a path for every Collector item on every row redraw, and date formatters are created once per language instead of once per row. / **文件列表滚动和悬停更流畅**:判断「是否已在收集器里」时,不再每次重绘每一行都为每个收集项重建并标准化路径;日期格式化器也改成每种语言只创建一次,而不是每行创建一次。

### Fixed / 修复
- **Scan could crash or lose a folder**: the scanner wrote its top-level results from two threads without a lock, which on a disk or home folder with many files next to folders could crash or leave a top-level folder out (a total that is too small). / **扫描可能崩溃或丢掉文件夹**:扫描器在两个线程里同时写顶层结果却没有加锁,扫描整盘或主目录(顶层既有很多文件又有文件夹)时可能崩溃,或漏掉某个顶层文件夹,使总大小偏小。
- **Duplicates: all copies could end up in the Trash**: "Keep the oldest of each" and "Keep only this one" now take the kept file out of the Collector first, and skip groups where every copy is already covered by a collected folder, so one copy of each group always stays. / **重复文件:可能把整组副本都移进废纸篓**:「每组保留最早的一份」和「只保留这一份」现在会先把要保留的文件从收集器里拿出来,整组都已被某个已收集的文件夹覆盖时则跳过,所以每组始终至少留一份。
- **After moving things to the Trash, the scan results stay consistent**: the By-extension view, the saved scan and the reports no longer keep counting the trashed bytes (when the removed items contain small files that can't be attributed to an extension, the By-extension view falls back to the scan tree instead of showing stale numbers); trashing a 1–2 MB duplicate now also lowers the folder totals; and if the folder you were viewing (or one of its parents) is trashed, you are taken back to the nearest folder that still exists instead of staring at a deleted one. / **移到废纸篓后,扫描结果保持一致**:「按扩展名」视图、已保存的扫描结果和报告不再继续统计已删除的字节(如果删掉的内容里有无法归到某个扩展名的小文件,「按扩展名」会改用扫描树统计,而不是显示过时的数字);删除 1~2 MB 的重复文件后,所在文件夹的总大小也会相应减少;正在查看的文件夹(或它的上级)被移进废纸篓时,会自动回到最近一个还存在的文件夹,而不是停留在已删除的文件夹上。
- **Compare window: stale or racy results**: quickly switching between earlier scans could leave the header showing one date with another scan's numbers, and moving files to the Trash while a comparison was running could corrupt it. The comparison now works on a private snapshot of the current scan and only the latest selection's result is shown. / **对比窗口:结果错乱**:快速切换不同的历史扫描时,标题可能显示一个日期却配着另一次扫描的数字;对比计算期间把文件移进废纸篓还可能让计算出错。现在对比使用当前扫描的一份独立快照,并且只显示最近一次选择对应的结果。
- **Less freezing after cleaning up**: the saved scan is now rewritten once, shortly after you stop moving files to the Trash, instead of copying the whole scan tree on the main thread after every single item; and a scan that was superseded by a newer one no longer builds a full copy of its tree (and stopped scans never did), which also lowers peak memory. / **清理后不再那么卡**:已保存的扫描结果现在只在你停止移动文件到废纸篓之后写一次,而不是每清理一项就在主线程把整棵扫描树拷一遍;被新扫描取代的扫描也不再白白生成整棵树的拷贝(被停止的扫描本来就不会),峰值内存也随之降低。
- **Hard links are counted once**: files that share the same data through hard links (pnpm store, Homebrew, git objects…) used to be counted once per name, so scan totals and the "safe to clean" sizes in Space hogs could add up to more than the space really used. Only the first link is counted now; the other names still show, with size 0. Because scanning is parallel, which name carries the size can differ between scans, but the totals are the same. / **硬链接只算一次**:通过硬链接共享同一份数据的文件(pnpm store、Homebrew、git 对象等)以前每个名字都会算一遍,扫描总数和「占用大户」里「可安全清理」的大小因此可能比真实占用的空间还大。现在只计第一个链接,其余的名字仍会显示,但大小为 0。由于扫描是并行的,大小记在哪个名字下每次可能不同,但总数是一样的。
- **CSV export is safe to open in a spreadsheet**: a file named like `=HYPERLINK(...)` or `@SUM(...)` is no longer run as a formula by Excel / Numbers; such cells now start with a `'` and show as plain text. / **导出的 CSV 可以放心用表格软件打开**:名字像 `=HYPERLINK(...)` 或 `@SUM(...)` 的文件,不再会被 Excel / Numbers 当成公式执行;这类单元格现在以 `'` 开头,按纯文本显示。
- **Duplicate search now follows the scanner's rules**: it no longer walks into other volumes (external or network drives, disk images), `/Volumes` or cloud-sync folders when searching from `/`, and searching inside `~/Library` now really skips it, as the screen says. / **重复文件查找现在遵循和扫描器相同的规则**:从 `/` 查找时不再进入其它卷(外接盘、网络盘、磁盘映像)、`/Volumes` 和云盘目录;在 `~/Library` 里面查找时也会真正跳过,和界面上写的一致。

## [1.0] - 2026-11-06

### Added / 新增
- **Three display styles** for the right-hand view: the existing *Ring* chart, a new *Squares* treemap (nested rectangles sized by space, click to drill in, *Up* button to go back, right-click for Collector / Reveal / Trash) and an expandable *Tree* list (chevrons to expand, size bars, percentages, double-click to open a folder). The choice is remembered. / 右侧视图新增**三种显示方式**:原来的「环形图」、新的「方块图」(按占用空间大小嵌套排布的方块,点击进入,「上一级」按钮返回,右键可加入收集器 / 在 Finder 中显示 / 移到废纸篓)和可展开的「树形列表」(箭头展开、带大小条和百分比、双击打开文件夹)。选择会被记住。
- **Disk-read scan animation**: while scanning, a disk platter spins and a read head swings across the tracks, lighting up the sectors it reads, which then dim to a "read" color. / **读盘扫描动画**:扫描时显示一张旋转的盘片,磁头在磁道间来回寻道,读到的扇区会亮起,然后暗成「已读」的颜色。
- **Memory is released while the window is hidden**: 3 minutes after the window is closed (or after a quiet login launch), DiskLens drops the scan tree and everything derived from it, leaving only the menu bar monitor in memory. Opening the window again reloads the saved scan and returns to the folder you were in. Nothing is released while a scan or duplicate search is running, when the Collector has items, when a scan was stopped early, or while the window is minimized to the Dock. / **窗口隐藏后释放内存**:关掉窗口(或开机安静启动)3 分钟后,DiskLens 会释放扫描树和所有由它派生的数据,内存里只剩菜单栏监控。再次打开窗口时会从已保存的扫描结果重新载入,并回到之前所在的文件夹。正在扫描 / 查找重复文件、收集器里有内容、扫描被中途停止、窗口最小化在 Dock 里时都不会释放。
- **Build number**: the app version is now shown as `1.0 (build N)` (e.g. in the About panel), where N is the number of commits, so every change gets a new build number automatically. / **Build 号**:应用版本现在显示为 `1.0 (build N)`(如「关于 DiskLens」里),N 为 git 提交数,每次改动提交后自动加 1。

### Changed / 变更
- README now shows two more screenshots (the scan animation and the Squares view), and the *Fast scanning* description matches the current scanner. / README 里多了两张截图(扫描动画和方块图),「快速扫描」的描述也改成与现在的扫描器一致。
- The README screenshot is now a real screenshot of DiskLens (ring view of the whole disk) instead of a placeholder. / README 里的截图换成了 DiskLens 的真实截图(整盘的环形图视图),不再是占位图。
- **Much faster scanning**: directories are now scanned in parallel at every level (before, only the top level was, so most of a full-disk scan ran on one core), and folders are read in batches with `getattrlistbulk` instead of one system call per file. A full-disk scan of this Mac dropped from about 47 s to about 14 s, and /usr from 5.7 s to 0.6 s. Peak memory during a scan also fell from about 1 GB to about 90 MB. / **扫描速度大幅提升**:现在每一层目录都并行扫描(以前只有第一层并行,整盘扫描大部分时间只用到一个核),并且用 `getattrlistbulk` 批量读目录,不再每个文件一次系统调用。这台 Mac 的整盘扫描从约 47 秒降到约 14 秒,/usr 从 5.7 秒降到 0.6 秒;扫描时的峰值内存也从约 1 GB 降到约 90 MB。
- **More accurate sizes for APFS-compressed files**: they used to be counted as 0 bytes, so totals ran slightly low (about 1.3 GB on a full disk). Sizes now match `du` / "size on disk" exactly. Folders full of compressed files can therefore appear a little larger than before. / **APFS 压缩文件的大小更准确**:以前把它们算成 0 字节,所以总数略微偏小(整盘约少 1.3 GB)。现在和 `du` / 「占用空间」逐字节一致,所以满是压缩文件的文件夹会比以前大一点。
- **Squares view polish**: tiny blocks that used to pile up in the corners are merged into one grey "Small items" block; names that don't fit are cut with an ellipsis instead of being clipped mid-letter; folders get a darker title strip so nested levels read clearly; the hovered block gets an outline; and the hover info (name, location, size, share of the folder) moved to a bar below the chart so it no longer covers blocks. / **方块图细节优化**:原来堆在角落里的碎方块现在合并成一个灰色的「小项目」方块;放不下的名字用省略号截断,不再从字母中间硬切;文件夹顶部有一条稍深的标题带,嵌套层级更清楚;悬停的方块有描边;悬停信息(名称、位置、大小、占该文件夹的比例)移到图表下方的信息栏,不再盖住方块。
- **Tree list polish**: click a row to expand or collapse it (double-click still opens the folder); size bars and folder icons use the same colors as the ring and squares views; *Expand one more level* and *Collapse all* buttons; indent guide lines; the full path shows as a tooltip; a hint line at the bottom. / **树形列表细节优化**:单击一行即可展开 / 折叠(双击仍是进入文件夹);占比条和文件夹图标的颜色与环形图、方块图一致;新增「再展开一层」和「全部折叠」按钮;缩进引导线;悬停显示完整路径;底部有操作提示。
- Documented the packaging recipe (fixed signing certificate by SHA-1 hash, build number, build directory) in `CLAUDE.md`. / 在 `CLAUDE.md` 里记录了打包方法(用证书 SHA-1 哈希做固定签名、build 号、编译目录)。
- **Toolbar adapts to narrow windows**: scan buttons no longer get truncated ("Choose Fo…"). When space is tight they switch to icon-only (with tooltips), then *Compare* does too; *Stop Scan* always keeps its label. / **工具栏适应窄窗口**:扫描按钮不再被截断成「Choose Fo…」;空间不够时依次变成只显示图标(悬停有文字提示),再轮到「对比」;「停止扫描」始终保留文字。
- `make_app.sh` accepts `DISKLENS_SIGN_IDENTITY` (a certificate name or, if several certificates share a name, its SHA-1 hash) to sign with a fixed certificate. Ad-hoc signing (the default) changes the app's identity on every build, so macOS drops the Full Disk Access grant after each repackage and scans silently miss protected folders; a fixed certificate keeps the grant. / `make_app.sh` 支持用 `DISKLENS_SIGN_IDENTITY`(证书名,钥匙串里有同名证书时用它的 SHA-1 哈希)指定固定证书签名。默认的临时(ad-hoc)签名每次打包身份都会变,macOS 会在每次重新打包后丢掉「完全磁盘访问权限」,扫描就会悄悄漏掉受保护的目录;用固定证书则权限只需授予一次。
- **Cleaner scan animation over time**: sectors the read head has passed now fade out like a comet tail over a few seconds instead of staying lit, so the platter no longer turns into a solid wall of "read" blocks during a long scan and you can always see where the head just was. Fewer, larger tracks and sectors. / **扫描动画长时间运行也保持清爽**:磁头读过的扇区会像彗星尾巴一样在几秒内慢慢淡出,不再一直亮着,所以长时间扫描时盘片不会变成一整面「已读」的砖墙,始终能看出磁头刚读过哪里;磁道和扇区的数量减少、每块更大。
- **Cloud-synced folders are excluded from scans**: `~/Library/Mobile Documents` (iCloud Drive and app containers) and `~/Library/CloudStorage` (Dropbox, OneDrive, Google Drive…) are skipped, since DiskLens is about local disk usage and not-downloaded cloud files take no local space. This also makes scans faster. Choosing one of these folders as the scan target still scans it. / **扫描排除云同步目录**:`~/Library/Mobile Documents`(iCloud 云盘和各 App 的 iCloud 容器)和 `~/Library/CloudStorage`(Dropbox、OneDrive、Google Drive 等)会被跳过,因为 DiskLens 看的是本地磁盘占用,没下载的云端文件本来就不占本地空间,跳过后扫描也更快。如果直接选这些文件夹作为扫描目标,仍然会扫描。
- **Redesigned scan animation**: a dark metallic platter with a rotating sheen, thin tracks and distinct sectors. Sectors the read head is on glow white-cyan, then settle into a deep teal "read" color, using one cohesive teal-blue palette instead of a rainbow. A tapered, shadowed head arm with a glowing head and a dashed beam to the hub. Works in both light and dark appearance. / **重新设计扫描动画**:深色金属盘片,带旋转的反光、细磁道和分明的扇区。磁头正在读的扇区会发出白青色辉光,然后沉淀成深青色的「已读」;整体统一用青蓝色系,不再是彩虹色。磁头臂是带阴影的锥形,磁头会发光,并有一条虚线激光指向盘心。浅色和深色外观下都清晰。
- `make_app.sh` now builds into `~/Library/Caches/disklens-build` (override with `DISKLENS_BUILD_DIR`) instead of the project's `.build`, because a project inside an iCloud-synced Documents folder made builds extremely slow. / `make_app.sh` 现在把编译产物放到 `~/Library/Caches/disklens-build`(可用 `DISKLENS_BUILD_DIR` 修改),不再放在项目的 `.build` 里,因为项目位于 iCloud 同步的 Documents 时编译会慢到卡住。
- **Smoother ring chart on hover**: the outline of every ring segment is now computed once per layout and reused, so moving the mouse over the chart only recolors the hovered segment instead of rebuilding thousands of outlines on every move, which lowers CPU use. / **环形图悬停更流畅**:每个扇形的轮廓现在每次布局只计算一次并复用,鼠标在图上移动时只需要给悬停的扇形换颜色,不再每次移动都重新生成成千上万段轮廓,降低 CPU 占用。
- **Much lower memory while scanning**: small files (under 2 MB, which end up in the "Small items" bucket anyway) no longer get a node of their own during the scan, so scanning a disk with millions of files peaks at a fraction of the memory it used to. Totals, charts and cached results are unchanged. / **扫描时内存占用大幅降低**:小于 2 MB 的小文件(最后本来就合并进「小文件」)在扫描时不再单独建节点,扫描有几百万个文件的磁盘时内存峰值只有原来的一小部分。总大小、图表和缓存结果都不变。
- **Smaller scan results in memory**: folders and files no longer each keep a full copy of their path or an ID string. / **扫描结果在内存里更小**:每个文件夹和文件不再各自保存一份完整路径和 ID 字符串。
- Scanning, duplicate search and the Space Hogs measurement now release temporary system objects as they go instead of piling them up until the job ends. / 扫描、查找重复文件和统计占用大户时会边做边释放系统产生的临时对象,不再堆到任务结束才释放。
- Saved scans are read through memory mapping and the raw file data is released before the in-memory tree is built, so loading a cached scan needs less memory at once. / 读取已保存的扫描结果时改用内存映射,并在构建内存中的树之前释放原始数据,载入缓存时同一时刻占用的内存更少。
- Duplicate search runs at background priority and no longer fills the system file cache with files it reads only once, so the Mac stays responsive and other apps keep their cache. / 查找重复文件改为后台优先级运行,并且不再用只读一遍的文件占满系统文件缓存,Mac 保持流畅,其他程序的缓存也不会被挤掉。
- The scanning animation is capped at 30 fps, and background timers (progress, disk monitor) allow the system to coalesce wake-ups, which lowers CPU use and energy impact. / 扫描动画限制为 30 帧/秒,后台定时器(进度、磁盘监控)允许系统合并唤醒,降低 CPU 占用和耗电。

### Fixed / 修复
- **Status bar text was squeezed into vertical columns when the window was narrow**: the capacity legends (Used / Purgeable / Free) and the Clear Cache label no longer wrap. When space is tight the status bar now switches to a compact layout — first the Full Disk Access link shrinks to an icon, then the three legends collapse into a single "available" number. / **窗口变窄时底部状态栏的文字被挤成竖排**:容量图例(已用 / 可清除 / 空闲)和「清除缓存」按钮不再换行;空间不够时状态栏会自动切换成紧凑布局——先把「完全磁盘访问权限」链接缩成图标,再把三个图例合并成一个「可用」数字。
- The `/.nofollow` skip added earlier never matched because that directory's path carries a trailing slash (`/.nofollow/`), so whole-disk scans still counted it (649 GB extra). Paths are now compared without the trailing slash. / 之前加的 `/.nofollow` 跳过其实没生效:这个目录的路径末尾带斜杠(`/.nofollow/`),和跳过列表对不上,整盘扫描仍会多算 649 GB。现在比较路径时会先去掉末尾斜杠。
- **Scanning the whole disk counted everything twice (or more)**: macOS exposes `/.nofollow` (and `/.resolve`, `/.vol`) at the root as path-lookup entries, and listing `/.nofollow` returns a second copy of the entire root, so the scan walked `/.nofollow/Users`, `/.nofollow/System/Volumes/Data`, `/.nofollow/Volumes/…` and reported totals far above the disk's real size (e.g. 1.92 TB on a 460 GB disk). These entries are now skipped by the scanner and the duplicate finder. / **扫描整个磁盘时所有内容被重复统计**:macOS 在根目录下提供 `/.nofollow`(以及 `/.resolve`、`/.vol`)这类路径解析入口,列出 `/.nofollow` 会得到整个根目录的第二份拷贝,于是扫描会再走一遍 `/.nofollow/Users`、`/.nofollow/System/Volumes/Data`、`/.nofollow/Volumes/…`,总大小远超磁盘实际容量(例如 460 GB 的磁盘显示 1.92 TB)。扫描器和重复文件查找现在都会跳过这些入口。
- **Scan totals could far exceed the disk's real usage**: scanning no longer crosses file system boundaries (like `du -x`). Disk images mounted inside the folder tree (Xcode simulator runtimes, system asset images), external and network volumes and automount points are skipped, so the same data is no longer counted twice. Scanning `/` still includes your Data volume. / **扫描总大小可能远超磁盘实际用量**:扫描不再跨越文件系统边界(类似 `du -x`)。挂载进目录树的磁盘映像(Xcode 模拟器运行时、系统资源镜像)、外接盘、网络卷和自动挂载点都会被跳过,同一份数据不再被重复统计;从 `/` 扫描时仍会包含个人数据所在的 Data 卷。
- Packaging with `make_app.sh` no longer fails at code signing with "detritus not allowed" when the project lives in a Finder/iCloud-synced folder. / 项目放在 Finder / iCloud 同步的文件夹里时,用 `make_app.sh` 打包不再在签名步骤报 "detritus not allowed"。

### Removed / 移除
- The *Stop Scan* button in the middle of the scanning screen; use *Stop Scan* in the toolbar. / 扫描界面中间的「停止扫描」按钮;请使用工具栏里的「停止扫描」。

## [0.23.0] - 2026-11-06

### Added / 新增
- **Menu bar only mode**: a *Menu bar only (hide the Dock icon)* option (menu bar panel and the Space Alert menu). While the window is closed DiskLens disappears from the Dock and lives only in the menu bar; opening the window brings the Dock icon back so the window behaves normally (focus, ⌘ shortcuts, ⌘Tab), and it hides again when you close the window. A minimized window keeps the Dock icon so you can restore it. / **纯菜单栏模式**:新增「仅在菜单栏显示(隐藏 Dock 图标)」选项(菜单栏面板和「空间提醒」菜单里都有)。窗口关闭时 DiskLens 从 Dock 里消失,只留在菜单栏;打开窗口时 Dock 图标会暂时回来,让窗口能正常使用焦点、⌘ 快捷键和 ⌘Tab,关掉窗口后再次隐藏。最小化的窗口会保留 Dock 图标,方便还原。

### Changed / 变更
- Menu bar only mode is ignored while the menu bar icon is turned off (the option is greyed out), otherwise there would be no way to open the app. / 菜单栏图标被关掉时,纯菜单栏模式不会生效(选项会置灰),否则就没有入口可以打开应用。

## [0.22.0] - 2026-11-06

### Added / 新增
- **Quiet launch at login**: when DiskLens is started automatically at login it no longer opens its window or steals focus. It starts in the menu bar only (no Dock icon) and keeps monitoring; opening the window from the menu bar icon restores the normal Dock icon. / **开机启动时不弹窗口**:开机(登录)时自动启动的 DiskLens 不再打开窗口,也不抢焦点,只在菜单栏里安静地待着(没有 Dock 图标)并继续监控;从菜单栏图标打开窗口时会恢复正常的 Dock 图标。
- A *Show the window when launched at login* checkbox in the menu bar panel for anyone who prefers the old behavior. / 菜单栏面板里新增「开机启动时显示窗口」复选框,想要原来行为的可以勾上。

### Changed / 变更
- If the menu bar icon is turned off, a login launch still shows the window, because there would otherwise be no way to open it. / 如果菜单栏图标被关掉了,开机启动时仍会显示窗口,否则就没有任何入口可以打开它。
- Bringing the app to the front at launch moved into the app delegate so it can be skipped for login launches. / 启动时把窗口调到最前面的动作移到了 AppDelegate 里,这样开机启动时可以跳过。

## [0.21.0] - 2026-11-06

### Added / 新增
- **Menu bar icon**: a drive icon with your available space (e.g. `38 GB`) lives in the menu bar and turns into a warning triangle when space is low. Click it for a capacity panel (available / used / purgeable / free), *Open DiskLens Window*, the Space Alert settings, *Show available space in the menu bar*, *Launch at login*, and *Quit DiskLens*. / **菜单栏图标**:菜单栏里常驻一个磁盘图标,旁边显示可用空间(如 `38 GB`),空间不足时变成警告三角。点开是容量面板(可用 / 已用 / 可清除 / 空闲),并有「打开 DiskLens 窗口」、空间提醒设置、「菜单栏里显示可用空间」、「开机时自动启动」和「退出 DiskLens」。
- **Closing the window no longer quits DiskLens**: the window is just hidden, so disk monitoring, the menu bar icon and background notifications keep working, and your scan results and Collector are still there when you reopen it from the menu bar icon or the Dock. Quit with ⌘Q or *Quit DiskLens* in the menu bar panel. / **关闭窗口不再退出 DiskLens**:窗口只是被隐藏,磁盘监控、菜单栏图标和后台通知继续工作;从菜单栏图标或 Dock 图标重新打开窗口时,扫描结果和收集器内容都还在。用 ⌘Q 或菜单栏面板里的「退出 DiskLens」才会真正退出。
- **Launch at login** (packaged `DiskLens.app` only). / **开机时自动启动**(仅打包后的 `DiskLens.app` 可用)。
- The Space Alert menu has a *Show icon in the menu bar* switch. / 「空间提醒」菜单里新增「在菜单栏显示图标」开关。

### Changed / 变更
- Disk monitoring is now owned by the app rather than the window, so it keeps running when the window is closed. / 磁盘监控现在归整个 App 所有,不再依附于窗口,所以关掉窗口后依然继续。

## [0.20.0] - 2026-11-06

### Added / 新增
- **Low disk space alert**: DiskLens checks the startup disk's *available* space (free + purgeable, the same figure Finder and System Settings show) once a minute. When it drops below your limit, a red banner appears at the top — "Disk space is running low: only 38 GB available (7%)" — with *Find space hogs* (jumps to the Hogs tab) and *Dismiss*. After the space recovers, the next drop alerts you again. / **磁盘快满时提醒**:DiskLens 每分钟检查一次启动磁盘的「可用空间」(空闲 + 可清除,和访达、系统设置里显示的一致)。低于你设定的值时,窗口顶部出现红色提示条,例如「磁盘空间不足:只剩 38 GB 可用(7%)」,带「找出占用大户」(直接跳到占用大户页)和「忽略」按钮;空间恢复后,下次再不足会重新提醒。
- A **Space Alert** menu in the status bar to pick the limit: off, below 10 / 20 / 50 / 100 GB, or below 10% / 15% / 20% (default: below 10%). / 状态栏新增「**空间提醒**」菜单,可选阈值:关闭、不足 10 / 20 / 50 / 100 GB,或不足 10% / 15% / 20%(默认不足 10%)。
- **System notification** when DiskLens is in the background (at most once every 6 hours). It only works in the packaged `DiskLens.app`; when run with `swift run` the option is disabled, because system notifications would crash an unpackaged build. / DiskLens 在后台时还会发**系统通知**(最多每 6 小时一次)。只有打包后的 `DiskLens.app` 支持;用 `swift run` 直接运行时该选项会置灰,因为未打包的程序调用系统通知会崩溃。

## [0.19.0] - 2026-11-06

### Added / 新增
- **After a scan finishes, a banner tells you how much the total changed since the last scan** — e.g. "12.3 GB more than the last scan (3 days ago): 410 GB → 422 GB" (orange when it grew, green when it shrank, grey when practically unchanged). The *See what changed* button opens the Compare window straight away; ✕ dismisses it. It is not shown for stopped (incomplete) scans or when results are loaded from the saved cache. / **扫描完成后,顶部会提示总大小比上次扫描多了 / 少了多少**,例如「比上次扫描(3 天前)多了 12.3 GB(410 GB → 422 GB)」(变大橙色、变小绿色、基本没变灰色)。点「查看差异」直接打开对比窗口,点 ✕ 关闭。手动停止的(不完整)扫描和从缓存载入的结果不会显示这个提示。

### Changed / 变更
- History snapshot file names now include the total size, so the previous scan's size is read instantly without decoding the whole file. Snapshots saved by the previous version still work (their size is read once the slow way). / 历史快照的文件名里现在带上总大小,取上一次扫描的大小不需要解码整个文件。上一版保存的快照仍然可用(只是第一次需要用慢办法读出大小)。

## [0.18.0] - 2026-11-06

### Added / 新增
- **Compare scans** (new *Compare* button in the toolbar): compares the scan you are looking at with an earlier one to show what grew or shrank. The window shows the total change, the time span, and how many large files are new or removed; a *Folder hierarchy* tab lets you drill from the biggest changes down to the exact folder (red = grew, green = shrank, with an *Other (small items)* row for the rest), and an *Individual files* tab lists files that grew, are new, shrank or were removed, with Collector and Reveal in Finder buttons. / **对比扫描**(工具栏新增「对比」按钮):把当前查看的扫描和之前的某次扫描对比,看磁盘是被什么撑大或腾出来的。窗口显示总大小变化、时间跨度、新增和删除的大文件个数;「文件夹层级」页可以从变化最大的地方逐层点进去找到具体文件夹(红色 = 变大,绿色 = 变小,其余汇总在「其他(小文件等)」);「单个文件」页列出增长、新增、减少、已删除的文件,可加入收集器或在 Finder 中显示。
- **Scan history**: every complete scan now also saves a snapshot, keeping the latest 8 per folder. The previous "latest result" is folded into the history the first time, so you can compare right after your next scan. / **扫描历史**:每次完整扫描都会另存一份快照,每个文件夹保留最近 8 份。第一次保存历史时,会把之前的「最新结果」也并进去,所以下次扫描完就能马上对比。

### Changed / 变更
- Moving items to the Trash only updates the latest saved result, not the history, so history snapshots stay exactly as they were scanned. / 移到废纸篓后只更新「最新结果」,不改历史快照,历史快照始终保持扫描时的样子。
- *Clear Cache* now also removes the history snapshots, and its size includes them. / 「清除缓存」现在也会清掉历史快照,显示的大小也包含它们。

## [0.17.0] - 2026-11-06

### Added / 新增
- **Exact extension totals for the scan root**: while scanning, DiskLens now records the exact size and file count of every extension across *all* files, including the small ones that are merged in the tree (e.g. hundreds of thousands of `.js` files in `node_modules`). On the scan root, *Types → By extension* shows these exact numbers; inside a subfolder it still uses the ≥ 2 MB approximation, with a note saying so. / **扫描根目录的精确扩展名总表**:扫描时记录**所有**文件(包括树里被合并掉的小文件,比如 `node_modules` 里几十万个 `.js`)按扩展名的精确大小和文件数。在扫描根目录上,「文件类型 → 按扩展名」显示这份精确数据;进到子文件夹后仍用 ≥ 2 MB 的近似统计,并有文字说明。
- The exact table is saved with the scan result, and the Markdown report uses it (with a note when it isn't available). / 精确总表随扫描结果一起保存;Markdown 报告也使用它(没有时会注明)。

### Changed / 变更
- Scan results saved by the previous version can still be loaded; they just don't have the exact table until you rescan. / 上一版保存的扫描结果仍然可以载入,只是在重新扫描之前没有精确总表。

## [0.16.0] - 2026-11-06

### Added / 新增
- **Sunburst highlights the selected extension**: after you click an extension on the *Types → By extension* list, the chart fades everything else and lights up the slices that contain it — the more of that extension a folder holds, the stronger its color. A pill below the chart shows what is highlighted (file count and size) and clears it with ✕. / **环形图高亮所选扩展名**:在「文件类型 → 按扩展名」里点一个扩展名后,图表会淡化其余部分,只点亮包含它的扇形,文件夹里这种文件越多颜色越鲜艳。图表下方的提示条显示正在高亮什么(文件数和大小),点 ✕ 取消。

### Changed / 变更
- In *By extension* mode the chart no longer shows the category legend (it only applies to *By category*) and no longer reuses a stale category highlight. / 「按扩展名」模式下,图表不再显示类别图例,也不会沿用之前选过的类别高亮。

## [0.15.0] - 2026-11-06

### Added / 新增
- **Usage by file extension**: the *Types* tab now has a *By category / By extension* switch. *By extension* ranks every extension (`.mp4`, `.dmg`, `.swift`, …) by total size with file count, percentage and a bar, plus a filter box. Click an extension to list its 200 largest files, with the usual Collector / Reveal / Trash actions. / **按扩展名统计占用**:「文件类型」页新增「按类别 / 按扩展名」切换。「按扩展名」按总大小排列所有扩展名(`.mp4`、`.dmg`、`.swift` 等),显示文件数、占比和占比条,带筛选框;点一个扩展名可列出该类型里最大的 200 个文件,同样支持加入收集器、在 Finder 中显示、移到废纸篓。
- Files of 2 MB or more are counted per extension exactly; the smaller files merged during the scan appear as one *Small items* row with their exact total size. / 2 MB 以上的文件按扩展名精确统计;扫描时合并掉的小文件显示成一行「小文件」,总大小是准确的。
- The Markdown report gets a *By Extension (top 20)* table. / Markdown 报告新增「按扩展名(前 20)」表格。

### Fixed / 修复
- After picking a file type on the *Types* tab, switching to *Largest*, *Hogs* or *Dupes* kept showing that type's file list instead of the tab you chose. The side panel now switches strictly by tab. / 在「文件类型」页点进某个类型后,再切到「大文件」「占用大户」「重复文件」,仍然显示那个类型的文件列表而不是所选标签;现在侧边栏严格按标签切换。

## [0.14.0] - 2026-11-06

### Added / 新增
- **Export scan report** (new *Export* menu in the toolbar). *Markdown report*: scanned location and time, disk capacity (used / purgeable / free), breakdown by file type, largest top-level folders and files, the 50 largest files with modified dates, plus Space Hogs, Duplicate Files and Collector contents if you have used those pages. *CSV file list*: every scanned file of 2 MB or more (path, name, size in bytes, size, type, modified time), UTF-8 with BOM so Excel and Numbers show Chinese correctly. / **导出扫描报告**(工具栏新增「导出」菜单)。*Markdown 报告*:扫描位置和时间、磁盘容量(已用 / 可清除 / 空闲)、按文件类型汇总、最大的第一层文件夹和文件、带修改时间的 50 个最大文件,以及你用过的「占用大户」「重复文件」和收集器内容。*CSV 文件清单*:扫描到的所有 2 MB 以上的文件(路径、名称、字节数、大小、类型、修改时间),UTF-8 带 BOM,Excel 和 Numbers 能正确显示中文。
- The report follows the interface language, and your home folder is shown as `~` in paths so a shared report doesn't reveal your user name. / 报告语言跟随界面语言;路径里的个人文件夹显示为 `~`,分享报告时不会暴露用户名。

## [0.13.0] - 2026-11-06

### Added / 新增
- **Find large files you haven't touched in a long time**: the *Largest* tab can now filter to files not modified in 3+ months / 6+ months / 1+ year / 2+ years, and sort by *Oldest first*. Each row shows how long ago the file was modified (orange when over a year; hover for the exact date). / **找出很久没碰过的大文件**:「大文件」页新增按修改时间筛选(超过 3 个月 / 6 个月 / 1 年 / 2 年没修改)和「最久未修改在前」排序;每一行显示文件多久前修改的(超过一年显示成橙色,悬停可看确切日期)。
- The list header shows the number of files and their total size. / 列表顶部显示文件个数和合计大小。

### Changed / 变更
- The scanner now records each file's last-modified time. Saved scan results from earlier versions are ignored once and rescanned automatically. / 扫描时会记录每个文件的最后修改时间。旧版本保存的扫描结果会被忽略一次,并自动重新扫描。

## [0.12.0] - 2026-11-06

### Added / 新增
- **Largest Files leaderboard** (new *Largest* tab): ranks the biggest files in the folder you are viewing, with rank number, file-type icon, relative path, size bar, and per-row Collector / Reveal in Finder / Trash actions. Filter by file type and choose Top 50 / 100 / 200; shows the total of the listed files. It reads the in-memory scan result, so it opens instantly. / **大文件排行榜**(新增「大文件」页):列出当前文件夹里最大的文件,带名次、类型图标、相对路径、大小占比条,每行可加入收集器、在 Finder 中显示或移到废纸篓。可按文件类型筛选,可选前 50 / 100 / 200 个,并显示合计大小。直接使用内存里的扫描结果,打开即显示。

### Changed / 变更
- The side panel is wider by default (440 px, up to 600 px) so five tabs fit; the *Duplicates* tab is labelled *Dupes* in English. / 侧边栏默认更宽(440 px,最宽 600 px),以便放下五个标签;英文里「重复文件」标签缩写为 *Dupes*。
- The leaderboard refreshes automatically after items are moved to the Trash. / 移到废纸篓后,排行榜会自动刷新。

## [0.11.0] - 2026-11-06

### Added / 新增
- **Duplicate file finder** (new *Duplicates* tab): searches the folder you are viewing for identical files with a minimum size of 1 / 10 / 100 MB. It groups by size, quick-hashes the first and last 64 KB, then confirms with a full SHA-256, using all CPU cores; it can be stopped at any time. Hard links are not counted as duplicates, and app bundles, `.git`, `node_modules` and `~/Library` are skipped for safety. / **重复文件查找**(新增「重复文件」页):在当前查看的文件夹里查找内容完全相同的文件,最小大小可选 1 / 10 / 100 MB。先按大小分组,再对首尾 64 KB 做快速哈希,最后用完整 SHA-256 确认,多核并行,可随时停止。硬链接不算重复;为安全起见,不包含应用包内部、`.git`、`node_modules` 和 `~/Library`。
- Per group: expand to see every copy's folder and modified date; reveal in Finder; *Keep this one* (adds all the others to the Collector); add a single copy to the Collector. At least one copy of each group is always kept. / 每组可展开查看每份的所在文件夹和修改时间,支持在 Finder 中显示、「保留这一份」(其余全部加入收集器)、单独加入收集器;每组始终至少保留一份。
- *Keep the oldest of each* – one click adds every group's extra copies to the Collector. / 「每组保留最早的一份」:一键把每组多出来的副本都加入收集器。
- `CHANGELOG.md`, plus a contributor rule (`CLAUDE.md`) and a pre-commit hook (`.githooks/pre-commit`) so every code change must come with a changelog entry. / 新增更新日志,以及约定文件 `CLAUDE.md` 和提交前检查脚本,保证每次改动都要同步写入更新日志。

### Changed / 变更
- The side-panel tab labels are shorter (*Types*, *Hogs*) so four tabs fit. / 侧边栏标签名称缩短(英文 *Types*、*Hogs*),以便放下四个标签。
- After items are moved to the Trash, the duplicate results are refreshed automatically. / 移到废纸篓后,重复文件结果会自动刷新。

### Fixed / 修复
- README project layout now lists every source file. / README 的项目结构补全了所有源文件。

## [0.10.0] - 2026-11-06

### Added / 新增
- **Space Hogs tab** – measures 20 well-known space eaters (Xcode DerivedData / device support / archives / simulators, Homebrew, npm, Yarn, pnpm, CocoaPods, Gradle, pip, Cargo, Docker, caches, logs, iOS backups, Trash, Downloads, Messages attachments, Photos library), labels each *Safe to clean* / *Be careful* / *Info*, shows the recommended cleanup command with a copy button, and can add all safe items to the Collector in one click. / **占用大户页**:统计 20 个常见占空间位置的大小,标注「可清理 / 谨慎 / 仅提示」,显示推荐清理命令(可一键复制),并可一键把所有「可清理」项加入收集器。
- **Stop Scan button** (toolbar and scanning screen). The partial result is shown with an "incomplete" banner and is never saved to the cache. / **停止扫描按钮**(工具栏和扫描画面)。已扫到的部分会显示,并带「结果不完整」横幅,不会保存为缓存。

### Changed / 变更
- The Collector now detects containment by file path, so adding a folder merges any already-collected items inside it. / 收集器改为按文件路径判断包含关系,放入文件夹时会自动合并其中已收集的项目。
- Moving an item that is not part of the scan tree (e.g. a space hog) to the Trash now also removes it from the scan tree and saved cache. / 移动不在扫描树里的项目(如占用大户)到废纸篓时,会同步从扫描树和已保存的缓存里去掉。

## [0.9.0] - 2026-11-06

### Added / 新增
- **English / 中文 interface switch** (🌐 menu in the toolbar). The choice is remembered; the default follows the system language. / **中英文界面切换**(工具栏 🌐 菜单),选择会被记住,默认跟随系统语言。
- **Apple Books-inspired color themes**: Original (follows system), Paper, Calm, Quiet, Night. Backgrounds, accent color and chart colors adapt. / **参考 Apple Books 的配色方案**:原始(跟随系统)、纸张、柔和、安静、夜间,背景、强调色和图表颜色随之变化。
- Switching language or theme rebuilds the UI without losing the scan result or the Collector contents. / 切换语言或配色不会丢失扫描结果和收集器内容。

### Changed / 变更
- App icon: disk centered, smaller magnifier, silver magnifier color (chosen from six options). / 图标:盘片居中,放大镜缩小,放大镜改为银白色(从六个备选中选定)。

## [0.8.0] - 2026-11-06

### Changed / 变更
- **New app icon**: a disk platter with a magnifying glass (replaces the plain sunburst icon). / **新图标**:磁盘盘片加放大镜(取代原来的纯环形图图标)。

## [0.7.0] - 2026-11-06

### Added / 新增
- **Clear Cache button** in the status bar, showing the cache size; asks for confirmation and only deletes DiskLens's own cache files. / 状态栏新增**清除缓存按钮**,显示缓存大小;确认后只删除 DiskLens 自己的缓存文件。

## [0.6.0] - 2026-11-06

### Added / 新增
- **Saved scan results**: every completed scan is stored in `~/Library/Application Support/DiskLens/` and reloaded instantly on launch, with a banner showing when it was scanned and a Rescan button. Trashed items are removed from the saved result too. / **保存扫描结果**:每次完整扫描的结果保存到 `~/Library/Application Support/DiskLens/`,下次启动立即载入,顶部横幅显示扫描时间并提供「重新扫描」;移到废纸篓的项目也会同步从缓存里去掉。
- The last scanned folder is remembered. / 记住上次扫描的文件夹。

## [0.5.0] - 2026-11-06

### Added / 新增
- **Color the sunburst by file type** in File Types mode: slices use their dominant type's color; picking a type in the legend highlights where it lives and fades the rest. / **环形图按文件类型着色**:每个扇形用其主要类型的颜色;在图例里选一个类型会高亮其分布并淡化其余。
- Type legend below the chart. / 环形图下方新增类型图例。
- `README.md` (English + 中文), MIT `LICENSE`, and a README screenshot placeholder. / 新增中英文 `README.md`、MIT 许可证和截图占位图。

## [0.4.0] - 2026-11-06

### Added / 新增
- **File type breakdown**: a *Folders / File Types* switch in the side panel; eight categories (video, audio, images, documents, archives / installers / disk images, apps, code / dev files, other) with a stacked overview bar. / **按文件类型汇总**:侧边栏新增「文件夹 / 文件类型」切换;八个类别(视频、音频、图片、文档、压缩包/安装包/磁盘映像、应用程序、代码/开发文件、其他),带堆叠总览条。
- Click a type to list its 200 largest files (≥ 2 MB), with the same actions as the folder list. / 点击某个类型,列出该类型里最大的 200 个文件(≥ 2 MB),支持和文件夹列表相同的操作。

## [0.3.0] - 2026-11-06

### Added / 新增
- **Purgeable space display**: the status bar splits the startup volume into Used / Purgeable / Free, with an explanatory popover and a shortcut to Storage settings. / **可清除空间显示**:状态栏把启动磁盘分成「已用 / 可清除 / 空闲」,带说明弹窗和「储存空间」设置快捷入口。
- First app icon (colored sunburst). / 第一版应用图标(彩色环形图)。

## [0.2.0] - 2026-11-06

### Added / 新增
- **Scan animation**: rotating colored rings with a live byte count and the directory being scanned. / **扫描动画**:旋转的彩色圆环,实时显示已统计大小和正在扫描的目录。
- **Sunburst reveal animation** when a scan finishes and when drilling into a folder. / 扫描完成和进入子目录时,环形图有**顺时针展开动画**。
- **Collector**: drag slices or list rows into the tray at the bottom (or use the add button / context menu), review the total, then move everything to the Trash at once. / **拖拽收集器**:把环形图扇形或列表行拖进底部托盘(也可用按钮或右键菜单加入),查看总大小后一次性移到废纸篓。

## [0.1.0] - 2026-11-06

### Added / 新增
- Initial release: native SwiftUI macOS disk analyzer. / 首个版本:原生 SwiftUI macOS 磁盘分析工具。
- Interactive **sunburst chart** (4 rings): click to drill in, click the center to go up, hover for name and size, breadcrumb navigation. / 交互式**环形图**(4 圈):点击进入、点中心返回、悬停显示名称和大小、面包屑导航。
- **Parallel scanner**; items under 2 MB are merged into a "Small items" node to save memory. / **并行扫描器**;小于 2 MB 的项目合并成「小文件」节点以节省内存。
- Size-sorted file list with percentage bars; reveal in Finder; move to Trash with confirmation. / 按大小排序、带占比条的文件列表;在 Finder 中显示;确认后移到废纸篓。
- Choose any folder, scan the home folder, or scan the whole disk; volume capacity bar; Full Disk Access shortcut. / 可选任意文件夹、扫描个人文件夹或整个磁盘;磁盘容量条;「完全磁盘访问权限」快捷入口。
- `make_app.sh` to build a signed `DiskLens.app` bundle. / 提供 `make_app.sh` 打包 `DiskLens.app`。

[Unreleased]: https://github.com/Exposer/DiskLens/compare/main...HEAD
