/**
 * 战线卡片组件（P1 驾驶舱的复用单元）
 *
 * 对应 PRD P1「四张战线卡、负荷条、进度环」与 FR-3.1「一键完成」。
 *
 * 组件通信方式：
 * - @Prop：父 → 子单向传递，子组件只读。这里传的都是基本类型，
 *   避免直接传对象带来的深层状态同步问题。
 * - 普通回调属性 onComplete / onUndo：子 → 父，把用户操作交回页面处理。
 *   组件自己不改数据，符合「状态提升」原则。
 */

@Component
export struct GoalCard {
  @Prop name: string = '';
  @Prop typeLabel: string = '';
  @Prop levelLabel: string = '';
  @Prop action: string = '';
  @Prop streak: number = 0;
  @Prop targetValue: number = 1;
  @Prop actualValue: number = 0;
  @Prop unit: string = '';
  @Prop themeColor: string = '#64748B';
  @Prop done: boolean = false;

  onComplete: () => void = () => {};
  onUndo: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      // 左侧色条：用战线类型色区分四条线
      // 关键：这里不能写 .height('100%')。
      // 父 Row 的高度是由内容撑出来的，此时百分比高度会被解析成"占满可用空间"，
      // 色条会把整张卡撑高，文字被挤在中间一小块。
      // 正确做法是用 alignSelf(ItemAlign.Stretch) 让色条在交叉轴（垂直方向）
      // 自适应拉伸到与内容同高，卡片高度始终由中间文字决定。
      Column()
        .width(4)
        .alignSelf(ItemAlign.Stretch)
        .borderRadius(2)
        .backgroundColor(this.themeColor)

      // 中间：战线信息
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

          Text(this.levelLabel)
            .fontSize(11)
            .fontColor('#6B7280')
            .border({ width: 1, color: '#D1D5DB' })
            .borderRadius(4)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        .width('100%')

        Text(this.action)
          .fontSize(14)
          .fontColor('#4B5563')
          .width('100%')

        Text(`连续 ${this.streak} 天`)
          .fontSize(12)
          .fontColor('#9CA3AF')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      // 右侧：进度环 + 操作按钮「横向并排」
      // 改为 Row 后，右侧高度由原来的 48+8+30=86px 降为 max(40, 30)=40px，
      // 卡片高度改由中间三行文字决定（约 73px + 28px padding ≈ 101px）。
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
