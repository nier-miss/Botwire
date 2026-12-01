---
name: Bench report
about: Submit a Botwire benchmark record to grow the reference table
labels: bench
body:
  - type: markdown
    attributes:
      value: |
        Run Botwire, press **[t]** on the first screen (or use `-Bench`), wait for
        the run to finish, and paste the **entire record block** below. The block
        contains card, driver, model, engine, and the measured speeds - no
        personal data. Submissions are public and merged into `cards.json` at
        the next release.
  - type: textarea
    id: record
    attributes:
      label: Record block
      description: Paste everything from "BOTWIRE-BENCH" to the last line it printed.
      render: text
    validations:
      required: true
