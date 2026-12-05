/**
 * 历史记录页（PRD P1「查看记录」）
 *
 * 对应 FR-12.7 体验原则：只跟用户自己的历史比，不排名、不羞辱。
 * 因此本页只客观陈列「哪天、哪条战线、完成了什么、几点完成」，
 * 不做评级、不与他人比较、不显示贬损文案。
 *
 * 页面职责：只做布局与事件转发；分组规则在 HistoryViewModel，
 * 数据读取在 LongArcRepository。
 *
 * 关于 ForEach 的 key（承接问题 003 的经验）：
 * 本页是只读展示，加载后数据不再变化，所以外层用 date、内层用 taskId 这种
 * 稳定 key 即可——组件不会因为数据变化需要刷新。
 * 如果以后加了「在记录页撤销完成」这类操作，就必须把可变字段拼进 key，
 * 否则会重现「数据变了、界面没变」的问题。
 */

import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { HistoryViewModel, HistoryDayGroup, HistoryItem } from '../viewmodel/HistoryViewModel';

@Entry
@Component
struct History {
  private vm: HistoryViewModel = new HistoryViewModel();
  @State groups: HistoryDayGroup[] = [];
  @State totalCount: number = 0;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';

  /**
   * 页面出现时加载数据。
   *
   * 驾驶舱用 router.pushUrl 的默认 Standard 模式跳转过来，
   * 每次进入都会创建全新的 History 实例和 ViewModel，
   * 所以 aboutToAppear 每次都会执行、每次都读到库里的最新数据。
   * 无需额外处理「返回后刷新」——这正是 Standard 模式的好处。
   */
  aboutToAppear(): void {
    this.loadData();
  }

  private async loadData(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await this.vm.load(context);
      // 整体替换 @State 数组，确保 UI 拿到全新引用
      this.groups = this.vm.groups.slice();
      this.totalCount = this.vm.totalCount;
      this.errorMessage = '';
    } catch (err) {
      this.errorMessage = '记录加载失败，请重试';
    } finally {
      this.isLoading = false;
    }
  }

  build() {
    Column() {
      // ── 顶部标题栏 ─────────────────────────────
      Row() {
        Text('查看记录')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')

        Blank()

        Button('返回')
          .fontSize(13)
          .height(32)
          .padding({ left: 14, right: 14 })
          .backgroundColor('#FFFFFF')
          .fontColor('#374151')
          .border({ width: 1, color: '#D1D5DB' })
          .onClick(() => {
            router.back();
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 12 })

      // ── 累计概览（中性陈述，不做评价）───────────
      Row() {
        Text(`累计完成 ${this.totalCount} 项`)
          .fontSize(13)
          .fontColor('#6B7280')
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 8 })

      if (this.isLoading) {
        Row() {
          LoadingProgress()
            .width(24)
            .height(24)
            .color('#2B6CB0')
          Text('正在加载记录…')
            .fontSize(13)
            .fontColor('#6B7280')
            .margin({ left: 8 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 40 })
      }

      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(13)
          .fontColor('#D94841')
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8 })
      }

      // ── 按日期分组的记录列表 ────────────────────
      if (!this.isLoading && this.groups.length === 0 && this.errorMessage.length === 0) {
        Column({ space: 12 }) {
          Text('还没有完成记录')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#6B7280')
          Text('回到驾驶舱完成今天的动作后，记录会保存在这里。')
            .fontSize(13)
            .fontColor('#9CA3AF')
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 80, left: 40, right: 40 })
      }

      Scroll() {
        Column({ space: 16 }) {
          ForEach(this.groups, (group: HistoryDayGroup) => {
            Column({ space: 8 }) {
              // 日期标题行
              Row() {
                Text(group.label)
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#1F2937')
                Blank()
                Text(`${group.count} 项`)
                  .fontSize(12)
                  .fontColor('#9CA3AF')
              }
              .width('100%')

              // 当天完成的各条记录
              ForEach(group.items, (item: HistoryItem) => {
                Row({ space: 10 }) {
                  Column()
                    .width(4)
                    .alignSelf(ItemAlign.Stretch)
                    .borderRadius(2)
                    .backgroundColor(item.themeColor)

                  Column({ space: 4 }) {
                    Row({ space: 8 }) {
                      Text(item.goalName)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#1F2937')
                      Text(item.timeLabel)
                        .fontSize(11)
                        .fontColor('#9CA3AF')
                    }
                    Text(`${item.action} · ${item.actualValue}/${item.targetValue} ${item.unit} · ${item.levelLabel}`)
                      .fontSize(12)
                      .fontColor('#6B7280')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(12)
                .backgroundColor('#FFFFFF')
                .borderRadius(10)
              }, (item: HistoryItem) => item.taskId)
            }
            .width('100%')
          }, (group: HistoryDayGroup) => group.date)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 24 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F3F4F6')
  }
}
