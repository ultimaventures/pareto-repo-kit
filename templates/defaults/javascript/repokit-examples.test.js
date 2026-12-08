// Example tests — seeded by `repo-kit setup`. Four tests,
// one per universal category (see TESTING.md in this
// folder). The subject under test is a tiny stand-in
// function: point the tests at your real code as it
// arrives, and delete the stand-in when your own tests
// replace these.
import { describe, expect, it } from "vitest";

// The stand-in subject: join the non-blank words with
// single spaces. Replace with your project's real code.
function joinWords(words) {
  return words
    .map((w) => w.trim())
    .filter((w) => w.length > 0)
    .join(" ");
}

describe("repokit examples", () => {
  it("smoke: the project starts", () => {
    // Point this at your real entry point (import your
    // module, boot your app).
    expect(typeof joinWords).toBe("function");
  });

  it("golden path: known input, known output", () => {
    expect(joinWords([" alpha ", "", "beta"])).toBe("alpha beta");
  });

  it("empty input is handled gracefully", () => {
    expect(joinWords([])).toBe("");
  });

  // Regression slot — see TESTING.md. When you fix a bug,
  // write its test here, named for the bug, and un-skip
  // it.
  it.skip("regression slot", () => {
    throw new Error("replace with a real regression test");
  });
});
