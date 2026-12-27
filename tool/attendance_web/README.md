# 软件2615 班级考勤网页版

## iPhone 操作

1. 用 Safari 打开[软件2615 班级考勤](https://kaoqin.yiyu14.top/)，点「分享」并选择「添加到主屏幕」。如有「作为网页 App 打开」选项，请开启。可参考 [Apple 的操作说明](https://support.apple.com/zh-cn/guide/iphone/iphea86e5236/ios)。
2. 第一次从主屏幕图标打开时保持联网。点右上角「？」查看离线文件状态。Safari 标签页和主屏幕入口可能分别保存数据，建议固定使用同一入口。
3. 在「花名册」导入含「姓名」或「学生姓名」列的 `.xlsx`，也可粘贴姓名，每行一人。核对后保存。可以跳过这一步，登记时直接填姓名。
4. 选教学周，点「登记考勤」。选同学、日期、考勤类型和节次。可直接点课程选节，临时调课时按实际节次修改。点已保存的记录可修改或删除。
5. 点「预览导出」核对人数、行数和节数。可下载 Excel，支持文件分享的浏览器也可直接打开系统分享面板。导出文件按学校模板保留 A 至 K 列，最后一列为备注，不含学号列。不连续节次自动拆行。
6. 「？」中的「保存备份」会导出本机名单和全部周次的 JSON 备份。清理网站数据、切换入口、删除网页 App 或换手机前，请把备份保存到可信位置。恢复会替换现有记录，请先另存现有备份。每周交表使用 Excel。

## 数据范围

网页不需要登录。名单和记录仅写入当前入口的本机存储，不会同步给其他人或 Flutter 客户端。网站只请求同源静态资源。备份含姓名和考勤信息，请自行保管。不要把真实名单、备份或已填表格复制进项目或站点目录。

校历和选课建议由构建时的课表生成，页面会显示课表更新时间。调整课表或进入新学期时需重新构建。生成物包含学校空白模板、班别、院系、班主任、日期和选节需要的课程简称、节次，不包含学生花名册、通知、任课教师或教室。

## 构建与预览

在 Flutter 项目根目录运行以下命令。默认使用仓库内的课表。也可以将最近核对过的课表 JSON 文件路径作为唯一参数传给 `build.dart`。

```sh
flutter pub get
dart run tool/attendance_web/build.dart
python3 -m http.server 8080 --bind 127.0.0.1 --directory build/attendance-web
```

打开 [本机预览](http://127.0.0.1:8080/)。用于手机时，只将构建成功的 `build/attendance-web/` 发布到独立的 HTTPS 站点根目录。不要上传整个 `build/`。使用支持 `_headers` 的静态托管，或按该文件配置响应头。服务工作线程仅缓存网页资源。使用固定域名以便读取原有本机记录。

## 更新线上版本

现有网址对应独立的 Cloudflare Worker `kaoqin-2615`。项目的 [Wrangler 配置](wrangler.jsonc) 只发布静态目录。网站首页使用 `Cache-Control: public, no-transform` 避免代理自动插入[访问统计脚本](https://developers.cloudflare.com/web-analytics/faq/)。此配置不修改博客及其他子域名。

更新时核对班别、学期和课表更新时间，完成构建及本地回归测试。确认输出目录只有工具、图标、课表摘要、空白模板和响应头配置，再从项目根目录运行以下命令。第一条只检查配置，第二条才会更新线上版本。

```sh
wrangler deploy --config tool/attendance_web/wrangler.jsonc --no-autoconfig --dry-run
wrangler deploy --config tool/attendance_web/wrangler.jsonc --no-autoconfig
```

## 回归测试

先完成构建。测试脚本需要 Node.js、Playwright 和 WebKit。可在临时目录安装测试依赖。

```sh
deps="$(mktemp -d)"
npm install --prefix "$deps" --no-save playwright@1.56.0
"$deps/node_modules/.bin/playwright" install webkit
NODE_PATH="$deps/node_modules" node tool/attendance_web/smoke.cjs
```

脚本使用独立的模拟 iPhone 浏览器上下文和虚构姓名。它会启动本地临时服务器，覆盖换周、导入、批量冲突、导出、备份恢复、多窗口写入和小屏布局。切断本地 HTTP 响应后再次加载并导出，用以检查离线能力。系统分享面板仅用模拟接收方检查文件交接，仍需真机确认。

把 `https://kaoqin.yiyu14.top/` 作为 `smoke.cjs` 的唯一参数可以检查线上入口。在线测试会校验响应头和脚本来源，确认离线缓存接管刷新，不会切断远端服务。测试日期对应 2026 年秋季学期，切换学期时应一起更新测试日期和课程断言。
