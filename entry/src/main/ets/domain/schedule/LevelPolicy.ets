/**
 * 三档换算（FR-2.2 保底 / 标准 / 冲刺）
 *
 * 详细设计 6.1 只给了 downgrade()（降档），没给"三档怎么从保底算出来"。
 * 本文件补上这一层，并且只在这里算 —— 引擎、VM、卡片都调它，不各自乘倍数。
 *
 * 换算规则（可配置，改这里不影响别处）：
 * - 一般战线：标准 = 保底 × 1.5，冲刺 = 保底 × 2
 * - PROJECT 项目复利型：目标量固定 1 个产出物（"推进一个增量"再多就是两件事了），
 *   档位只改预计投入时长：标准 × 2、冲刺 × 3
 *
 * 为什么 DAILY_RIGID 也用乘法：
 * 康复的保底是"10 分钟"，标准就是 15 分钟、冲刺 20 分钟——加量不加动作种类，
 * 符合 PRD 8.2「只降档不断签」的语义（动作品类不变，时长可调）。
 */

import { Goal, GoalType, TaskLevel } from '../../model/Goal';

/** 换算结果：目标量 + 预计时长 */
export interface LevelPlan {
  targetValue: number;
  estimatedMinutes: number;
}

/** 档位倍率（一般战线） */
export function factorForLevel(level: TaskLevel): number {
  if (level === TaskLevel.SPRINT) {
    return 2;
  }
  if (level === TaskLevel.STANDARD) {
    return 1.5;
  }
  return 1;
}

/** 档位序号：保底 0 / 标准 1 / 冲刺 2，用于步进判断 */
export function levelIndex(level: TaskLevel): number {
  if (level === TaskLevel.SPRINT) {
    return 2;
  }
  if (level === TaskLevel.STANDARD) {
    return 1;
  }
  return 0;
}

/** 序号 → 档位 */
export function levelOf(index: number): TaskLevel {
  if (index >= 2) {
    return TaskLevel.SPRINT;
  }
  if (index === 1) {
    return TaskLevel.STANDARD;
  }
  return TaskLevel.MINIMUM;
}

/**
 * 按档位算出这一档的目标量与预计时长。
 *
 * Math.max(1, ...) 是必要的：保底 1 题时 ×1.5 四舍五入回 2，但保底 1 分钟时
 * 不能算出 0 分钟——目标量为 0 的任务在卡片上会显示 0%，用户会以为坏了。
 */
export function planForLevel(
  goal: Goal,
  baseTarget: number,
  baseMinutes: number,
  level: TaskLevel
): LevelPlan {
  if (goal.type === GoalType.PROJECT) {
    const minutesFactor: number =
      level === TaskLevel.SPRINT ? 3 : (level === TaskLevel.STANDARD ? 2 : 1);
    return {
      targetValue: Math.max(1, baseTarget),
      estimatedMinutes: Math.max(1, Math.round(baseMinutes * minutesFactor))
    };
  }
  const factor: number = factorForLevel(level);
  return {
    targetValue: Math.max(1, Math.round(baseTarget * factor)),
    estimatedMinutes: Math.max(1, Math.round(baseMinutes * factor))
  };
}
