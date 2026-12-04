# OTA 下载线路

`GET https://skytide.asia/api/OTA` 的 `versionName`、`versionCode`、
`downloadUrl`、`releaseNotes` 仍按旧格式返回，新增可选的
`downloadUrls` 字符串数组。保留 `downloadUrl`，旧版继续使用它；
新版以它为线路一，再按数组顺序添加去重后的 HTTPS 地址，最多显示八条线路。

发布新版本时应先确认所有线路都提供**同一个已签名的 APK**，
再一并更新发布清单；若官网 `/api/download` 仍指向旧版本，不要把它放入新版本清单。
GitHub 直连与 SkyTide CDN 使用对应版本的 Release 路径，不能复用上一个版本的链接。
清单在服务器的 `/srv/skytide-ota/latest.json`；更新时先备份，再用同目录文件原子替换，
并从公网核对新 JSON 和各路线的 Range 响应。不要让服务器事先按香港网络速度替用户选线路。

点击「去下载」时，由设备并行请求各线路的前 128 KiB（最多等待约 5 秒），
选择最快返回有效 APK 样本的线路。测速失败时仍可尝试主线路或手动换线。
切换线路会以新线路重新下载，不混用不同线路的临时数据。

在 Android 上，系统 DownloadManager 负责下载、后台进度通知，以及相同任务的恢复。
点击弹窗外侧或「后台下载」不取消任务；点击右上角关闭按钮取消。
用「检测新版本」重新打开下载进度。下载完成后在 App 内点击「安装更新」，
先校验 APK 的包名、版本以及签名，再交给 Android 安装器；不同应用身份的 APK
不会覆盖安装。使用浏览器下载时，浏览器接管下载和安装包打开。
