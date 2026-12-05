/**
 * P1 今日驾驶舱
 *
 * 对应 PRD 17.3 页面清单 P1：看四线今日动作并推进。
 * 关键元素：四张战线卡、负荷条、进度环；主操作：完成 / 查看记录。
 *
 * 页面职责（详细设计 2.1）：
 * - 页面只做布局与事件转发，不写业务规则
 * - 业务规则都在 ViewModel 里，页面只调方法、拿结果、重建卡片
 *
 * 为什么用 @State cards 而不是 @State vm：
 * 组件里改对象内部字段（vm.tasks[0].actualValue = ...）不会触发 UI 刷新。
 * 所以这里持有「卡片数组」这个快照，每次操作后整体替换，UI 必然更新。
 */

import { DashboardViewModel, DashboardCard } from '../viewmodel/DashboardViewModel';
import { GoalCard } from '../components/GoalCard';

@Entry
@Component
struct Index {
  private vm: DashboardViewModel = new DashboardViewModel();
  @State cards: DashboardCard[] = [];
  @State progressPercent: number = 0;
  @State completedCount: number = 0;

  /**
   * 组件即将出现时初始化数据
   * 第三步接 RDB 后，这里会改成 await 服务层加载。
   */
  aboutToAppear(): void {
    this.refresh();
  }

  /**
   * 从 VM 重新拉取快照并刷新页面状态
   */
  private refresh(): void {
    this.cards = this.vm.buildCards();
    this.completedCount = this.vm.completedCount();
    this.progressPercent = Math.round(this.vm.progress() * 100);
  }

  build() {
    Column() {
      // ── 顶部标题区 ─────────────────────────────
      Row() {
        Column({ space: 4 }) {
          Text('长程')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
          Text(`${this.vm.today} · 今日驾驶舱`)
            .fontSize(13)
            .fontColor('#6B7280')
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Text(`${this.completedCount} / ${this.cards.length}`)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor('#111827')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 16 })

      // ── 负荷条（今日完成进度）─────────────────────
      Column({ space: 8 }) {
        Row() {
          Text('今日负荷')
            .fontSize(13)
            .fontColor('#6B7280')
          Blank()
          Text(`${this.progressPercent}%`)
            .fontSize(13)
            .fontColor('#374151')
        }
        .width('100%')

        Progress({
          value: this.completedCount,
          total: this.cards.length > 0 ? this.cards.length : 1,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(8)
          .color('#2B6CB0')
          .backgroundColor('#E5E7EB')
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 8 })

      // ── 四张战线卡 ──────────────────────────────
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.cards, (card: DashboardCard) => {
            GoalCard({
              name: card.goal.name,
              typeLabel: card.typeLabel,
              levelLabel: card.levelLabel,
              action: card.task.action,
              streak: card.goal.streak,
              targetValue: card.task.targetValue,
              actualValue: card.task.actualValue,
              unit: card.task.unit,
              themeColor: card.themeColor,
              done: card.task.completedAt > 0,
              onComplete: () => {
                this.vm.completeTask(card.task.taskId);
                this.refresh();
              },
              onUndo: () => {
                this.vm.undoTask(card.task.taskId);
                this.refresh();
              }
            })
          }, (card: DashboardCard) => card.task.taskId)

          // 占位说明：下一步会在这里接入「查看记录」入口
          Text('点击「完成」推进今日动作；本步骤数据仅保存在内存，重启应用会重置。')
            .fontSize(12)
            .fontColor('#9CA3AF')
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 12, bottom: 24 })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4 })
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
