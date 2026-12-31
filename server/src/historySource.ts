export type HistoryAffinity = {
  provider: string;
  kind: "artist" | "sound";
  id: string;
  affinity: number;
  confidence: number;
  observedAt: Date;
};

export interface HistorySource {
  load(userId: string): Promise<HistoryAffinity[]>;
}

/** Pilot stub: no Spotify or Apple Music history is connected. */
export class EmptyHistorySource implements HistorySource {
  async load(_userId: string): Promise<HistoryAffinity[]> {
    return [];
  }
}

export const historySource: HistorySource = new EmptyHistorySource();
