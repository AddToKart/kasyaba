import { describe, expect, it } from 'vitest';
import { passwordProblems } from './password-rules';

describe('password rules', () => {
  it('21: "juanpass" for juan fails uppercase, number, special and name rules', () => {
    const problems = passwordProblems('juanpass', { name: 'Juan', email: 'juan@example.com' });
    expect(problems).toHaveLength(4);
    expect(problems.join(' ')).toMatch(/uppercase/);
    expect(problems.join(' ')).toMatch(/number/);
    expect(problems.join(' ')).toMatch(/special/);
    expect(problems.join(' ')).toMatch(/must not contain your name/);
  });

  it('22 and 23: "Kasya#2026" and "Kasya#Budget26" pass every rule', () => {
    expect(passwordProblems('Kasya#2026', { name: 'Juan', email: 'juan@example.com' })).toEqual([]);
    expect(passwordProblems('Kasya#Budget26', { name: 'Juan', email: 'juan@example.com' })).toEqual([]);
  });

  it('rejects the email name and the service name', () => {
    expect(passwordProblems('Delacruz#99', { email: 'delacruz@example.com' })).toHaveLength(1);
    expect(passwordProblems('Kasyaba#2026')).toHaveLength(1);
  });
});
