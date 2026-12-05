/**
 * 战线卡片组件（P1 驾驶舱的复用单元）
 *
 * 对应 PRD P1「四张战线卡、负荷条、进度环」与 FR-3.1「一键完成」。
 *
 * 第 6 步的变化：
 * - 加了三档切换（保底 / 标准 / 冲刺），让 FR-2.2 的档位在界面上真的存在
 * - 展示"预计 X 分钟"，让用户知道今天这一档要花多久
 * - 连续天数改由 VM 用 effectiveStreak 算好再传进来（断签显示 0）
 *
 * 组件通信方式（沿用前几步的经验）：
 * - @Prop：父 → 子单向传递，子组件只读。传的都是基本类型/枚举，
 *   避免直接传对象带来的深层状态同步问题。
 * - 普通回调属性：子 → 父，把用户操作交回页面处理。
 *   组件自己不改数据，符合「状态提升」原则。
 *
 * 布局注意（问题 001 / 005 的教训）：
 * - 左侧色条用 alignSelf(ItemAlign.Stretch)，不能写 height('100%')
 * - 所有 width('100%') 的子项，父容器必须有确定宽度
 */

import { TaskLevel, taskLevelName } from '../model/Goal';

/** 三档的展示顺序与颜色 */
interface LevelChip {
  level: TaskLevel;
  label: string;
}

@Component
export struct GoalCard {
  @Prop name: string = '';
  @Prop typeLabel: string = '';
  @Prop action: string = '';
  @Prop level: TaskLevel = TaskLevel.MINIMUM;
  @Prop targetValue: number = 1;
  @Prop actualValue: number = 0;
  @Prop unit: string = '';
  @Prop estimatedMinutes: number = 0;
  @Prop streakDays: number = 0;
  @Prop themeColor: string = '#64748B';
  @Prop done: boolean = false;
  @Prop canAdjust: boolean = true;

  onComplete: () => void = () => {};
  onUndo: () => void = () => {};
  onLevelChange: (level: TaskLevel) => void = () => {};

  /** 三个档位按钮的数据（定义为方法而不是顶层常量，避免 ArkTS 对模块级对象数组的限制） */
  private levelChips(): LevelChip[] {
    return [
      { level: TaskLevel.MINIMUM, label: taskLevelName(TaskLevel.MINIMUM) },
      { level: TaskLevel.STANDARD, label: taskLevelName(TaskLevel.STANDARD) },
      { level: TaskLevel.SPRINT, label: taskLevelName(TaskLevel.SPRINT) }
    ];
  }

  build() {
    Row({ space: 12 }) {
      // 左侧色条：用战线类型色区分四条线
      // 关键：这里不能写 .height('100%')。
      // 父 Row 的高度是由内容撑出来的，此时百分比高度会被解析成"占满可用空间"，
      // 色条会把整张卡撑高，文字被挤在中间一小块。
      // 正确做法是用 alignSelf(ItemAlign.Stretch) 让色条在交叉轴（垂直方向）
      // 自适应拉伸到与内容同高，卡片高度始终由中间内容决定。
      Column()
        .width(4)
        .alignSelf(ItemAlign.Stretch)
        .borderRadius(2)
        .backgroundColor(this.themeColor)

      // 中间：战线信息 + 三档切换
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text(this.name)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor('#1F2937')

          Text(this.typeLabel)
            .fontSize(11)
            .fontColor(this.themeColor)
            .backgroundColor(this.themeColor + '1A') // 透明背景做标签底色
            .borderRadius(4)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        .width('100%')

        // 今日动作 + 当前档位的目标量
        Text(`${this.action} · ${this.targetValue} ${this.unit}`)
          .fontSize(14)
          .fontColor('#4B5563')
          .width('100%')

        // 三档切换：只改"今天使多大劲"，不改动作本身
        Row({ space: 6 }) {
          ForEach(this.levelChips(), (chip: LevelChip) => {
            Text(chip.label)
              .fontSize(11)
              .fontColor(chip.level === this.level ? '#FFFFFF' : '#6B7280')
              .backgroundColor(chip.level === this.level ? this.themeColor : '#F3F4F6')
              .borderRadius(9)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .onClick(() => {
                if (this.canAdjust && chip.level !== this.level) {
                  this.onLevelChange(chip.level);
                }
              })
          }, (chip: LevelChip) => chip.level.toString())
        }
        .width('100%')

        Text(`预计 ${this.estimatedMinutes} 分钟 · 连续 ${this.streakDays} 天`)
          .fontSize(11)
          .fontColor('#9CA3AF')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      // 右侧：进度环 + 操作按钮「横向并排」
      Row({ space: 8 }) {
        Stack() {
          Progress({
            value: this.actualValue,
            total: this.targetValue > 0 ? this.targetValue : 1,
            type: ProgressType.Ring
          })
            .width(40)
            .height(40)
            .color(this.themeColor)
            .backgroundColor('#E5E7EB')

          Text(`${Math.round(this.actualValue / (this.targetValue > 0 ? this.targetValue : 1) * 100)}%`)
            .fontSize(10)
            .fontColor('#374151')
        }
        .width(40)
        .height(40)

        if (this.done) {
          Button('撤销')
            .fontSize(12)
            .height(30)
            .padding({ left: 10, right: 10 })
            .backgroundColor('#F3F4F6')
            .fontColor('#6B7280')
            .onClick(() => {
              this.onUndo();
            })
        } else {
          Button('完成')
            .fontSize(12)
            .height(30)
            .padding({ left: 10, right: 10 })
            .backgroundColor(this.themeColor)
            .fontColor('#FFFFFF')
            .onClick(() => {
              this.onComplete();
            })
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ top: 10, right: 12, bottom: 10, left: 12 })
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
    .shadow({ radius: 6, color: '#1F293710', offsetX: 0, offsetY: 2 })
  }
}
