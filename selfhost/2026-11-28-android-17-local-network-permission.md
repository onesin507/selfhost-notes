# Android 17 开始管局域网访问：手机 App 连不上家里的自建服务时先查这个权限

**一句话结论**：Android 17 加了一个新的运行时权限 `ACCESS_LOCAL_NETWORK`。App 一旦把目标版本升到 Android 17（API 37），没有这个权限就连不了局域网里的设备：用内网 IP 访问 Home Assistant、Jellyfin、NAS 这类自建服务会直接超时，走公网不受影响。用户这边的解决办法，是在系统设置里给这个 App 开"附近设备"权限。

- 来源社区：Self-Host Weekly（2026-11-27）在本周要闻里提醒了这件事
  https://selfh.st/weekly/2026-11-27
- 官方文档：Android 17 行为变更 · Local network permission required for apps targeting Android 17
  https://developer.android.com/about/versions/17/behavior-changes-17
- 官方文档：Local network permission（页面最后更新 2026-11-25）
  https://developer.android.com/privacy-and-security/local-network-permission

## 官方文档说了什么

- **以前**：只要有 `INTERNET` 权限，App 就能随便访问局域网。Google 的理由是，这会被拿来给用户做指纹、间接推算位置。
- **现在**：目标版本是 Android 17（API 37）及以上的 App，**局域网访问默认被封**，要申请 `ACCESS_LOCAL_NETWORK` 运行时权限。它归在已有的 `NEARBY_DEVICES`（附近设备）权限组里。
- **封得很底层**：出站 TCP、入站 TCP、UDP 单播 / 组播 / 广播都算，而且是在网络栈里拦的，OkHttp、Cronet 这些网络库绕不过去。解析 `.local` 结尾的 mDNS 名字也要这个权限。
- **不受影响的**：访问互联网、走移动网络。如果手机的 DNS 服务器在局域网里，发到它 53 端口的 DNS 查询也不需要权限。
- **老 App 暂时没事**：目标版本低于 37 的 App，系统会默认给它这个权限。要等开发者把目标版本升上去以后，才会开始被拦。所以它不是一升级系统就全部失灵，而是某个 App 更新以后突然连不上。
- **已经给过同组权限的不再弹窗**：比如这个 App 之前拿到过蓝牙之类"附近设备"组里的权限，就不会再问。
- **WebView 跟着宿主 App 走**：App 里嵌的网页访问内网，继承这个 App 的权限状态。

## 对自建服务的影响：怎么认出来

典型症状（按官方文档的"报错"一节整理）：

- 某个 App 更新后，用 `http://192.168.x.x:端口` 连家里服务器**一直转圈、最后超时**，而不是报"拒绝连接"。TCP 被拦一般表现为超时，UDP 被拦会报 `EPERM`。
- 同一个 App 走公网域名却是好的。
- 自动发现（mDNS / SSDP，比如自动搜局域网里的服务器、`xxx.local` 这种地址）搜不到东西。
- 服务器日志里根本看不到这台手机的请求，因为包在手机上就被拦了。

这时候先别急着查防火墙、反向代理，先去手机上看权限。

## 怎么处理

**作为用户**

1. 系统设置 → 应用 → 找到这个 App → 权限 → 把"附近设备"（Nearby devices）打开。不同厂商的菜单名字可能略有不同。
2. App 自己弹窗问的时候别顺手点拒绝。拒绝或事后在设置里关掉，局域网流量就会被拦。
3. 用 Pi-hole、AdGuard Home 当家里 DNS 的不用担心：发到局域网 DNS 服务器 53 端口的查询在例外里。

**作为自己写 App / 维护开源客户端的人**（官方给了两条路）

- **A：用系统选择器，不要权限**。mDNS 发现用 `NsdManager` 配 `DiscoveryRequest.FLAG_SHOW_PICKER`，由系统弹窗让用户选一台设备；用 `registerServiceInfoCallback` / `resolveService` 拿到的 IP，连过去不需要 `ACCESS_LOCAL_NETWORK`。投屏类用 Google Cast 的 Output Switcher。
- **B：要长期、大范围访问局域网**（智能家居、IoT 管理这类），就在 `AndroidManifest.xml` 里声明 `ACCESS_LOCAL_NETWORK`，访问前检查有没有授权，没有就用 `requestPermissions()` 弹系统授权框，并且处理好用户拒绝和事后撤销。
- 目标版本还在 36 及以下的，官方明确说**不要**提前声明或申请这个权限。
- Android 16 时代的试用办法（`RESTRICT_LOCAL_NETWORK` 兼容开关加 `NEARBY_WIFI_DEVICES`）已经废弃。

示例（只是示意，按自己的工程改）：

```xml
<!-- AndroidManifest.xml：目标版本 37 及以上才加 -->
<uses-permission android:name="android.permission.ACCESS_LOCAL_NETWORK" />
```

## 注意事项和坑

- **"局域网地址"具体包括哪些网段，官方文档没有列清单**。像 Tailscale 的 100.x 地址、IPv6 的链路本地和 ULA 地址算不算，文档里没写，以实际表现为准。遇到觉得不该拦却拦了、或者该拦却没拦的，Google 在文档里留了反馈入口。
- **内外网同名的域名也可能中招**（这是我按文档的推断，没实测）：权限是按目标地址判断的。如果你用分流 DNS，让 `ha.example.com` 在家里解析成 192.168.x.x，那在家连的就还是局域网地址，一样要权限。
- **浏览器有自己的处理方式**：文档单独写了浏览器怎么判断连接是否被拦。浏览器里打不开内网面板，也先看浏览器的权限。
- **投屏可能受影响**：官方说很多投屏场景依赖局域网，相关 API 以后的版本还会再给。

## 适合谁

- 在家里跑 Home Assistant、Jellyfin / Emby、Immich、NAS、路由器管理界面，习惯用手机 App 直连内网 IP 的人。
- 维护自建服务 Android 客户端的开发者：把目标版本升到 37 之前，先把上面 A / B 两条路选好。
