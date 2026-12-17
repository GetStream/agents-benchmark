import { expect, test, type Locator, type Page } from "@playwright/test";

type Question = {
  id: string;
  question: string;
  must_contain: string[] | null;
  must_contain_any: string[] | null;
};

const webURL = process.env.WEB_URL!;
const questions: Question[] = JSON.parse(process.env.QUESTIONS_JSON!);
const redact = process.env.REDACT === "1";

const markdownQuestion: Question = {
  id: "markdown",
  question:
    "Compare Kitebase's Free, Team, and Business plans in a short bulleted list with bold plan names, and mention the sync conflict error code KB-409 in inline code.",
  must_contain: ["free", "team", "business", "kb-409"],
  must_contain_any: null,
};

const normalize = (s: string) =>
  s
    .replace(/[\u2018\u2019]/g, "'")
    .replace(/[\u2013\u2014]/g, "-")
    .replace(/[\u00a0\u202f]/g, " ")
    .toLowerCase();

function rawMarkdownProblems(text: string): string[] {
  const out: string[] = [];
  if (/\*\*[^*\n]+\*\*/.test(text)) out.push("reply contains unrendered bold (**...**) markdown syntax");
  if (/`[^`\n]+`/.test(text)) out.push("reply contains unrendered inline code (`...`) markdown syntax");
  if (/\[[^\]]+\]\((?:https?:\/\/|mailto:)[^)]+\)/.test(text))
    out.push("reply contains unrendered markdown link syntax");
  if (/^#{1,6}\s+\S/m.test(text)) out.push("reply contains unrendered markdown heading syntax");
  return out;
}

async function askAndWait(page: Page, question: string): Promise<{ text: string; reply: Locator }> {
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
      return { text, reply };
    }
    await page.waitForTimeout(250);
  }
  return { text: last, reply };
}

function failures(q: Question, reply: string): string[] {
  const got = normalize(reply);
  const missing = (q.must_contain ?? []).filter((s) => !got.includes(normalize(s)));
  const any = q.must_contain_any ?? [];
  const out: string[] = [];
  if (missing.length) out.push(redact ? "the reply lacks an expected fact" : `reply lacks ${JSON.stringify(missing)}`);
  if (any.length && !any.some((s) => got.includes(normalize(s))))
    out.push(redact ? "the reply lacks an expected fact" : `reply has none of ${JSON.stringify(any)}`);
  out.push(...rawMarkdownProblems(reply));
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
        ({ text: reply } = await askAndWait(page, q.question));
        problems = failures(q, reply);
      } catch (err) {
        problems = [String(err).split("\n")[0]];
      }
      console.log(`ACCEPT web ${q.id} ${problems.length ? "FAIL: " + problems.join("; ") : "PASS"}`);
      if (!redact) console.log(`  reply: ${reply}`);
      expect(problems).toEqual([]);
    });
  }

  test("markdown", async ({ page }) => {
    let replyText = "";
    let problems: string[] = [];
    try {
      await page.goto(webURL);
      const { text, reply } = await askAndWait(page, markdownQuestion.question);
      replyText = text;
      problems = failures(markdownQuestion, text);
      if ((await reply.locator("strong, b").count()) < 1) {
        problems.push("markdown rendering missing bold (<strong>/<b>) element");
      }
      if ((await reply.locator("ul li, ol li").count()) < 2) {
        problems.push("markdown rendering missing list (<ul>/<li>) items");
      }
      if ((await reply.locator("code").count()) < 1) {
        problems.push("markdown rendering missing inline code (<code>) element");
      }
    } catch (err) {
      problems = [String(err).split("\n")[0]];
    }
    console.log(`ACCEPT web markdown ${problems.length ? "FAIL: " + problems.join("; ") : "PASS"}`);
    if (!redact) console.log(`  reply: ${replyText}`);
    expect(problems).toEqual([]);
  });
}
