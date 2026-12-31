export class SeededRng {
  private state: bigint;

  constructor(seed: string) {
    this.state = hash(seed);
  }

  nextBig(): bigint {
    this.state = next(this.state);
    return this.state;
  }

  /** Uniform value in [0, 1). */
  nextUnit(): number {
    return Number(this.nextBig() % 1_000_000_000n) / 1_000_000_000;
  }

  shuffle<T>(items: T[]): T[] {
    const copy = [...items];
    for (let i = copy.length - 1; i > 0; i -= 1) {
      const j = Number(this.nextBig() % BigInt(i + 1));
      [copy[i], copy[j]] = [copy[j], copy[i]];
    }
    return copy;
  }
}

function hash(seed: string): bigint {
  let value = 5381n;
  for (const byte of Buffer.from(seed)) {
    value = ((value << 5n) + value + BigInt(byte)) & 0xffffffffffffffffn;
  }
  return value === 0n ? 0x9e3779b97f4a7c15n : value;
}

function next(state: bigint): bigint {
  state = (state + 0x9e3779b97f4a7c15n) & 0xffffffffffffffffn;
  let z = state;
  z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & 0xffffffffffffffffn;
  z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & 0xffffffffffffffffn;
  return z ^ (z >> 31n);
}
