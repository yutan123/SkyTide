# OTA 安装包与下载线路

`GET https://skytide.asia/api/OTA` 的 `versionName`、`versionCode`、
`downloadUrl`、`releaseNotes` 和可选的 `downloadUrls` 保持兼容，
顶层下载地址供旧客户端与官网继续使用。没有通用包时应填同一发布版的
ARM 64 位包及其镜像；仍不支持选包的 ARM 32 位和 x86_64 客户端需要手动下载安装适配包。
新版读取 `packages` 数组；旧清单未提供该数组时按单个安装包处理。

每个安装包填写自己的以下字段：

| 字段 | 说明 |
| --- | --- |
| `fileName` | Release APK 的文件名，例如 `SkyTide.apk` 或 `SkyTide-arm64-v8a.apk` |
| `abi` | `universal`、`arm64-v8a`、`armeabi-v7a`、`x86_64` 等 Android ABI |
| `versionCode` | 该 APK 实际的 Android 版本号；未填时继承顶层的版本号 |
| `downloadUrl` | 此包的主 HTTPS 下载地址 |
| `downloadUrls` | 可选，**同一个 APK** 的 HTTPS 镜像，去重后最多用八条线路 |

1.1.2 只有 `SkyTide.apk`，清单仅列一个 `universal` 包。
之后 GitHub Actions 只构建 `SkyTide-arm64-v8a.apk`、`SkyTide-armeabi-v7a.apk`
和 `SkyTide-x86_64.apk`，不再构建通用包。三个包使用相同的 `versionCode`，
签名和应用 ID 仍沿用现有配置。正式版发布前确认版本号高于上一版的所有包
（1.1.2 的版本号为 6），再将三个包填入清单。工作流只上传 Actions 构建产物，
不自动发布 Release 或修改线上 OTA。
主清单不可用时，GitHub 回退可按以上文件名识别通用包和分架构包。

发布新版本时应先确认所有线路都提供**同一个已签名的 APK**，
再一并更新发布清单；服务器的 `/api/download` 已下线，不托管 APK。
GitHub 直连与 SkyTide CDN 使用对应版本的 Release 路径，不能复用上一个版本的链接。
清单在服务器的 `/srv/skytide-ota/latest.json`；更新时先备份，再用同目录文件原子替换，
并从公网核对新 JSON 和各路线的 Range 响应。不要让服务器事先按香港网络速度替用户选线路。

推荐按 Android 系统返回的支持 ABI 顺序匹配，找不到匹配时推荐通用包。
架构信息只在本机使用；推荐仅作提示，用户必须选包后才能点击「去下载」。
点击后，由设备并行请求**所选包**各线路的前 128 KiB（最多等待约 5 秒），
选择最快返回有效 APK 样本的线路。测速失败时仍可尝试主线路或手动换线。
切换线路会以新线路重新下载，不混用不同线路的临时数据。

在 Android 上，系统 DownloadManager 负责下载、后台进度通知，以及相同任务的恢复。
点击弹窗外侧或「后台下载」不取消任务；点击右上角关闭按钮取消。
用「检测新版本」重新打开下载进度。下载完成后在 App 内点击「安装更新」，
先校验 APK 的包名、版本以及签名，再交给 Android 安装器；不同应用身份的 APK
不会覆盖安装。使用浏览器下载时，浏览器接管下载和安装包打开。
