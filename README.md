# Yuki Blog

The mobile app of [Yuki-blog](https://yiyu14.top), built for Class 2615.

- Dynamic class timetable with weekly overrides, synced from the blog's online data source (yiyu14.top, with GitHub raw and jsDelivr as fallbacks; offline falls back to the bundled asset).
- Built with Flutter.

## 每周考勤

1. 在「课表」选择周次，点「考勤」。初次使用可在「花名册」导入 `.xlsx` 文件，核对姓名后点「保存名单」。只读取第一张可见工作表的「姓名」或「学生姓名」列。也可手填，每行一人。
2. 点「登记考勤」，选择或输入姓名、日期、类型和节次。多人可用顿号分隔。可按当天课程批量选节，离线时请核对调课信息。点已保存的记录可修改或删除。
3. 在「预览导出」核对人数、行数和节数，点「导出 Excel」选定保存位置。不连续的节次自动分行。空周可导出空表。学校模板共 11 列，到 K 列「备注」为止，不含学号列。

花名册和考勤按班级保存在本机，切换校园演示账号不会隔离或清除数据。建议在个人设备上使用，清除应用数据前先导出需要留存的周表。请勿把真实花名册、登记文件或导出结果放进项目资源或测试目录。

### 手机浏览器使用考勤

在安卓浏览器或 iPhone Safari 打开[软件2615 班级考勤](https://kaoqin.yiyu14.top/)。已登记过的同学请沿用原浏览器或原主屏幕入口，可在「？」中备份和[检查更新](https://kaoqin.yiyu14.top/update)。网页和 Flutter 客户端共用填表规则，各自只在本机保存。详见[使用与维护说明](tool/attendance_web/README.md)。

## Development

```bash
flutter pub get
flutter analyze
flutter test
```
