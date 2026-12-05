/**
 * 策略注册表（目标类型 → 策略实例）
 *
 * 为什么用 switch 而不是 `Record<GoalType, GoalTypeStrategy>` 或 Map：
 * 1. ArkTS 严格模式下，以字符串枚举做键的对象字面量类型推断不稳定（前几步踩过，
 *    见 docs/02 问题 007 关于 `Record<Blocker, Strategy[]>` 的取舍）；
 * 2. switch 有编译期穷尽性提示，加新类型时容易发现漏改。
 *
 * 实例是模块级常量：策略本身无状态（输入都在参数里），没必要每次 new。
 */

import { GoalType } from '../../model/Goal';
import { GoalTypeStrategy } from './GoalTypeStrategy';
import { DeadlineStrategy } from './strategies/DeadlineStrategy';
import { DailyRigidStrategy } from './strategies/DailyRigidStrategy';
import { ProjectStrategy } from './strategies/ProjectStrategy';
import { MemoryStrategy } from './strategies/MemoryStrategy';

const DEADLINE_STRATEGY: GoalTypeStrategy = new DeadlineStrategy();
const DAILY_RIGID_STRATEGY: GoalTypeStrategy = new DailyRigidStrategy();
const PROJECT_STRATEGY: GoalTypeStrategy = new ProjectStrategy();
const MEMORY_STRATEGY: GoalTypeStrategy = new MemoryStrategy();

/** 按战线类型取策略；未知类型退回项目型（最保守：每天推进一个增量） */
export function strategyFor(type: GoalType): GoalTypeStrategy {
  if (type === GoalType.DEADLINE) {
    return DEADLINE_STRATEGY;
  }
  if (type === GoalType.DAILY_RIGID) {
    return DAILY_RIGID_STRATEGY;
  }
  if (type === GoalType.MEMORY) {
    return MEMORY_STRATEGY;
  }
  return PROJECT_STRATEGY;
}
