import { expect, test, type Page } from "@playwright/test";

type Question = {
  id: string;
  question: string;
  must_contain: string[] | null;
  must_contain_any: string[] | null;
};

const webURL = process.env.WEB_URL!;
const questions: Question[] = JSON.parse(process.env.QUESTIONS_JSON!);
const redact = process.env.REDACT === "1";

const normalize = (s: string) =>
  s
    .replace(/[\u2018\u2019]/g, "'")
    .replace(/[\u2013\u2014]/g, "-")
    .replace(/[\u00a0\u202f]/g, " ")
    .toLowerCase()
    .replace(/(\d+)-(minute|hour|day|week|month|year)s?\b/g, "$1 $2s");

async function askAndWait(page: Page, question: string): Promise<string> {
  const replies = page.getByTestId("assistant-message");
  const before = await replies.count();
  await page.getByTestId("chat-input").fill(question);
  await page.getByTestId("chat-send").click();
  await expect(replies).toHaveCount(before + 1, { timeout: 90_000 });
  const reply = replies.nth(before);
  let last = "";
  let stableSince = Date.now();
  const deadline = Date.now() + 120_000;
  while (Date.now() < deadline) {
    const text = (await reply.innerText()).trim();
    if (text !== last) {
      last = text;
      stableSince = Date.now();
    } else if (text && Date.now() - stableSince >= 3_000) {
      return text;
    }
    await page.waitForTimeout(250);
  }
  return last;
}

function failures(q: Question, reply: string): string[] {
  const got = normalize(reply);
  const missing = (q.must_contain ?? []).filter((s) => !got.includes(normalize(s)));
  const any = q.must_contain_any ?? [];
  const out: string[] = [];
  if (missing.length) out.push(redact ? "the reply lacks an expected fact" : `reply lacks ${JSON.stringify(missing)}`);
  if (any.length && !any.some((s) => got.includes(normalize(s))))
    out.push(redact ? "the reply lacks an expected fact" : `reply has none of ${JSON.stringify(any)}`);
  return [...new Set(out)];
}

if (process.env.CONVERSATION === "1") {
  test("conversation", async ({ page }) => {
    await page.goto(webURL);
    for (const q of questions) {
      await askAndWait(page, q.question);
    }
    await page.waitForTimeout(2_000);
    await page.close();
    const video = page.video();
    if (video && process.env.RECORD_DIR) await video.saveAs(`${process.env.RECORD_DIR}/web.webm`);
  });
} else {
  for (const q of questions) {
    test(q.id, async ({ page }) => {
      let reply = "";
      let problems: string[];
      try {
        await page.goto(webURL);
        reply = await askAndWait(page, q.question);
        problems = failures(q, reply);
      } catch (err) {
        problems = [String(err).split("\n")[0]];
      }
      console.log(`ACCEPT web ${q.id} ${problems.length ? "FAIL: " + problems.join("; ") : "PASS"}`);
      if (!redact) console.log(`  reply: ${reply}`);
      expect(problems).toEqual([]);
    });
  }
}
