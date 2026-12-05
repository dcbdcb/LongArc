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
 *
 * 本步骤变化：数据从内存改为 RDB，初始化变成异步，因此增加 isLoading 加载态。
 */

import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { TaskLevel } from '../model/Goal';
import { DashboardViewModel, DashboardCard } from '../viewmodel/DashboardViewModel';
import { GoalCard } from '../components/GoalCard';

@Entry
@Component
struct Index {
  private vm: DashboardViewModel = new DashboardViewModel();
  @State cards: DashboardCard[] = [];
  @State progressPercent: number = 0;
  @State completedCount: number = 0;
  @State note: string = '';
  @State isLoading: boolean = true;
  @State errorMessage: string = '';

  /**
   * 组件即将出现时异步加载数据
   * getContext(this) 拿到应用上下文传给 VM，VM 再传给仓储打开数据库。
   */
  aboutToAppear(): void {
    this.loadData();
  }

  /** 异步加载：先显示加载态，成功后刷新卡片 */
  private async loadData(): Promise<void> {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await this.vm.load(context);
      this.errorMessage = '';
      this.refresh();
    } catch (err) {
      this.errorMessage = '数据加载失败，请重启应用重试';
    } finally {
      this.isLoading = false;
    }
  }

  /** 从 VM 重新拉取快照并刷新页面状态 */
  private refresh(): void {
    this.cards = this.vm.buildCards();
    this.completedCount = this.vm.completedCount();
    this.progressPercent = Math.round(this.vm.progress() * 100);
    this.note = this.vm.note;
  }

  /**
   * ForEach 的 key：必须包含所有「会影响卡片渲染的可变字段」。
   *
   * ArkUI 里 key 不只用于标识身份，还用于变更检测：
   * 只用 taskId 时，点击「完成」后 taskId 没变，框架认定这一项没变，
   * 会复用旧的 GoalCard 实例、不重新执行 itemGenerator。
   * 而 GoalCard 的 @Prop 是值拷贝，只在组件创建时同步一次，
   * 于是实际值变了、卡片却还显示旧值——必须重启应用才恢复。
   *
   * 把 actualValue / completedAt / streak 拼进 key，
   * 这些字段一变 key 就变，框架会销毁旧组件并重建，
   * @Prop 拿到新值，卡片立即刷新。
   *
   * 代价是组件重建（内部状态丢失、动画打断），但 GoalCard 是无状态展示组件，
   * 只有四张卡，完全可接受。要保留组件内部状态时，
   * 应改用 @Observed 修饰数据对象 + 子组件用 @ObjectLink 接收。
   */
  private cardKey(card: DashboardCard): string {
    return card.task.taskId
      + '_' + card.task.level
      + '_' + card.task.targetValue
      + '_' + card.task.actualValue
      + '_' + card.task.completedAt
      + '_' + card.streakDays;
  }

  /** 一键完成：VM 写库成功后刷新界面 */
  private async completeTask(taskId: string): Promise<void> {
    try {
      await this.vm.completeTask(taskId);
      this.errorMessage = '';
      this.refresh();
    } catch (err) {
      this.errorMessage = '保存失败，请重试';
    }
  }

  /** 撤销完成 */
  private async undoTask(taskId: string): Promise<void> {
    try {
      await this.vm.undoTask(taskId);
      this.errorMessage = '';
      this.refresh();
    } catch (err) {
      this.errorMessage = '保存失败，请重试';
    }
  }

  /** 切换档位：切完重算卡片，UI 立刻显示新的目标量与进度环 */
  private async changeLevel(taskId: string, level: TaskLevel): Promise<void> {
    try {
      await this.vm.setLevel(taskId, level);
      this.errorMessage = '';
      this.refresh();
    } catch (err) {
      this.errorMessage = '切换档位失败，请重试';
    }
  }

  /**
   * 跳转到记录页。
   * url 必须与 main_pages.json 里注册的字符串完全一致（不含 .ets 后缀）。
   * 这里不传 params：记录页自己从仓储读全部数据，不需要驾驶舱带过去。
   */
  private openHistory(): void {
    router.pushUrl({ url: 'pages/History' });
  }

  /** 跳转到新增战线页（P7） */
  private openAddGoal(): void {
    router.pushUrl({ url: 'pages/AddGoal' });
  }

  /** 跳转到晚间闭环页（P6） */
  private openCheckin(): void {
    router.pushUrl({ url: 'pages/Checkin' });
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

        // 右侧：进度数字 + 两个入口按钮。
        // 关键：这个 Column 必须给显式宽度（问题 005 的教训）。
        // 父宽确定后，子项的 width('100%') 才有参照，不会塌陷成 0 宽。
        Column({ space: 4 }) {
          Text(`${this.completedCount} / ${this.cards.length}`)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
            .textAlign(TextAlign.End)
            .width('100%')

          // 两个入口横排：新增战线 + 查看记录，都有明确视觉边界
          Row({ space: 6 }) {
            Button('+ 新增')
              .fontSize(12)
              .height(30)
              .layoutWeight(1)
              .padding({ left: 6, right: 6 })
              .backgroundColor('#2B6CB0')
              .fontColor('#FFFFFF')
              .borderRadius(15)
              .onClick(() => {
                this.openAddGoal();
              })

            Button('记录')
              .fontSize(12)
              .height(30)
              .layoutWeight(1)
              .padding({ left: 6, right: 6 })
              .backgroundColor('#E6F1FB')
              .fontColor('#2B6CB0')
              .borderRadius(15)
              .onClick(() => {
                this.openHistory();
              })
          }
          .width('100%')
        }
        .width(150)
        .alignItems(HorizontalAlign.End)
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

      // ── 今日提示（超预算 / 连续未完成降档）──────────
      // 有提示时占一行；没有就整块不渲染，不留下空白。
      if (this.note.length > 0) {
        Row() {
          Text(this.note)
            .fontSize(12)
            .fontColor('#8B5E3C')
            .width('100%')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor('#FAEEDA')
        .borderRadius(8)
        .margin({ left: 20, right: 20, bottom: 8 })
      }

      // ── 晚间闭环入口（P6）─────────────────────────
      // 不放进右上角按钮行：那里已有两个按钮，加第三个会挤到看不清。
      // 独立一行 + 副标题，呼应 PRD"晚间 3 分钟"的场景语义。
      Column() {
        Row() {
          Column({ space: 2 }) {
            Text('今日闭环')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#1F2937')
            Text('3 分钟记录卡点，确认明日调整')
              .fontSize(11)
              .fontColor('#6B7280')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('›')
            .fontSize(24)
            .fontColor('#9CA3AF')
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .backgroundColor('#FFFFFF')
        .borderRadius(10)
        .onClick(() => { this.openCheckin(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
      .margin({ bottom: 12 })

      // ── 加载态 / 错误提示 ────────────────────────
      if (this.isLoading) {
        Row() {
          LoadingProgress()
            .width(24)
            .height(24)
            .color('#2B6CB0')
          Text('正在加载数据…')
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

      // ── 四张战线卡 ──────────────────────────────
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.cards, (card: DashboardCard) => {
            GoalCard({
              name: card.goal.name,
              typeLabel: card.typeLabel,
              action: card.task.action,
              level: card.task.level,
              targetValue: card.task.targetValue,
              actualValue: card.task.actualValue,
              unit: card.task.unit,
              estimatedMinutes: card.estimatedMinutes,
              streakDays: card.streakDays,
              themeColor: card.themeColor,
              done: card.task.completedAt > 0,
              canAdjust: card.canAdjust,
              onComplete: () => {
                this.completeTask(card.task.taskId);
              },
              onUndo: () => {
                this.undoTask(card.task.taskId);
              },
              onLevelChange: (level: TaskLevel) => {
                this.changeLevel(card.task.taskId, level);
              }
            })
          }, (card: DashboardCard) => this.cardKey(card))

          Text('点击「完成」推进今日动作；数据已保存到本地，重启应用不会丢失。')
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
