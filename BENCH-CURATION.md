# Reference-table curation rules

How submitted bench records become `cards.json` rows. Written before the first
submission arrived; these rules are the whole pipeline.

1. One row per key. The key is: card name + VRAM + model + build + engine build
   + protocol version. A new submission for an existing key replaces the old row
   only if it is better provenance (see 3); otherwise it is ignored.
2. Owner measurement wins ties. If the repo owner has measured a key, community
   rows for that key are not merged.
3. Community rows carry provenance: the submitter's issue link is kept in the
   `source` field. Rows without a resolvable issue are not merged.
4. No turnaround promise. Submissions are merged when a release happens to ship,
   not on a schedule.
5. The protocol is fixed: pp512, tg128, flash attention on, q8_0 KV cache,
   -ngl 99, -mg pinned by the launcher, -r 2 or more. Records from any other
   settings are not merged (the launcher only emits protocol records, so a
   mismatch means a hand-edited record).
6. Never interpolate, average, or fill gaps. If a card/config combination has
   no measurement, it shows nothing.
7. Records stamped `gpu_busy` (the GPU was already 10%+ busy with other work
   when the bench ran) are not merged: their numbers read low. The launcher
   warns the submitter to close GPU-heavy apps and re-run.

To submit: run Botwire, press [t] (or use -Bench), and paste the whole record
block into a new issue. The block is all we need; it contains no personal data.
