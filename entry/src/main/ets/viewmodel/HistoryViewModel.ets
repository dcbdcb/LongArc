/**
 * 历史记录页 ViewModel
 *
 * 对应 PRD P1「查看记录」主操作，以及 FR-12.7「只跟用户自己的历史比」。
 * 职责：
 * - 从仓储读取全部完成记录
 * - 把扁平的任务列表按日期分组，生成页面可直接渲染的结构
 * - 不写 SQL、不碰 UI 组件
 *
 * 为什么分组放在 VM 而不是页面：
 * 页面只负责「把分组数组画出来」，分组规则（按日期倒序、当天按完成时间倒序、
 * 日期标签怎么显示）属于数据处理，放在 VM 里才能独立验证和复用。
 */

import { common } from '@kit.AbilityKit';
import { Goal, GoalType, DailyTask } from '../model/Goal';
import { todayString } from '../model/SeedData';
import { LongArcRepository } from '../data/LongArcRepository';

/** 一条历史完成记录（页面展示用，已把 goalId 换成可读的战线名） */
export interface HistoryItem {
  taskId: string;
  goalName: string;
  action: string;
  actualValue: number;
  targetValue: number;
  unit: string;
  timeLabel: string;   // 完成时刻 HH:mm
  themeColor: string;
}

/** 一天的分组 */
export interface HistoryDayGroup {
  date: string;          // yyyy-MM-dd，用作 ForEach 的 key
  label: string;         // 今天 / 昨天 / 12月3日
  count: number;         // 当天完成条数
  items: HistoryItem[];
}

export class HistoryViewModel {
  groups: HistoryDayGroup[] = [];
  totalCount: number = 0;

  private repository: LongArcRepository = new LongArcRepository();
  private goals: Goal[] = [];
  private loaded: boolean = false;

  /** 异步加载：打开库 → 读战线（取名字）→ 读完成记录 → 分组 */
  async load(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return;
    }
    await this.repository.init(context);
    this.goals = await this.repository.loadGoals();
    const tasks = await this.repository.loadCompletedTasks();
    this.totalCount = tasks.length;
    this.groups = this.buildGroups(tasks);
    this.loaded = true;
  }

  /**
   * 按日期分组。
   *
   * 仓储已经按 task_date DESC, completed_at DESC 排好序，
   * 所以这里只要顺序遍历：日期变了就新开一组，否则往当前组里加。
   * O(n) 一次扫描完成，不需要先排序。
   */
  private buildGroups(tasks: DailyTask[]): HistoryDayGroup[] {
    const groups: HistoryDayGroup[] = [];
    let currentDate: string = '';
    for (const task of tasks) {
      if (task.date !== currentDate) {
        currentDate = task.date;
        groups.push({
          date: task.date,
          label: this.dayLabel(task.date),
          count: 0,
          items: []
        });
      }
      const group: HistoryDayGroup = groups[groups.length - 1];
      group.items.push({
        taskId: task.taskId,
        goalName: this.goalName(task.goalId),
        action: task.action,
        actualValue: task.actualValue,
        targetValue: task.targetValue,
        unit: task.unit,
        timeLabel: this.timeLabel(task.completedAt),
        themeColor: this.themeColor(task.goalId)
      });
      group.count++;
    }
    return groups;
  }

  /** 用 goalId 找战线名；找不到时给兜底文案，避免显示空白 */
  private goalName(goalId: string): string {
    for (const goal of this.goals) {
      if (goal.goalId === goalId) {
        return goal.name;
      }
    }
    return '已归档战线';
  }

  /** 日期标签：今天 / 昨天 / M月d日 */
  private dayLabel(date: string): string {
    const today: string = todayString();
    if (date === today) {
      return '今天';
    }
    if (date === this.shiftDate(today, -1)) {
      return '昨天';
    }
    const parts: string[] = date.split('-');
    const month: number = Number(parts[1]);
    const day: number = Number(parts[2]);
    return `${month}月${day}日`;
  }

  /** 在 yyyy-MM-dd 上加减天数，返回新的 yyyy-MM-dd */
  private shiftDate(date: string, delta: number): string {
    const parts: string[] = date.split('-');
    const d: Date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    d.setDate(d.getDate() + delta);
    const m: number = d.getMonth() + 1;
    const day: number = d.getDate();
    const mm: string = m < 10 ? `0${m}` : `${m}`;
    const dd: string = day < 10 ? `0${day}` : `${day}`;
    return `${d.getFullYear()}-${mm}-${dd}`;
  }

  /** 时间戳 → HH:mm */
  private timeLabel(completedAt: number): string {
    const d: Date = new Date(completedAt);
    const h: number = d.getHours();
    const m: number = d.getMinutes();
    const hh: string = h < 10 ? `0${h}` : `${h}`;
    const mm: string = m < 10 ? `0${m}` : `${m}`;
    return `${hh}:${mm}`;
  }

  /** 按战线类型取主题色，与驾驶舱卡片保持一致 */
  private themeColor(goalId: string): string {
    for (const goal of this.goals) {
      if (goal.goalId === goalId) {
        return this.colorOfType(goal.type);
      }
    }
    return '#64748B';
  }

  private colorOfType(type: GoalType): string {
    switch (type) {
      case GoalType.DEADLINE:
        return '#D94841';
      case GoalType.DAILY_RIGID:
        return '#2E7D5B';
      case GoalType.PROJECT:
        return '#2B6CB0';
      case GoalType.MEMORY:
        return '#8B5E3C';
      default:
        return '#64748B';
    }
  }
}
