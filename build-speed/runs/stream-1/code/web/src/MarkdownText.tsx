import React from "react";

interface MarkdownTextProps {
  text: string;
}

const INLINE_TOKEN_SOURCE =
  "(`[^`]+`|\\*\\*[^*\\n]+\\*\\*|\\[[^\\]]+\\]\\([^)]+\\)|https?:\\/\\/[^\\s)>,]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}|\\b(?:app|status|developers)?\\.?kitebase\\.example(?:\\/[^\\s.,)?:;!]*)?|\\*[^*\\n]+\\*)";

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const tokenRe = new RegExp(INLINE_TOKEN_SOURCE, "g");
  const nodes: React.ReactNode[] = [];
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = tokenRe.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }
    const token = match[0];
    const key = `${keyPrefix}-${idx++}`;

    if (token.startsWith("`") && token.endsWith("`")) {
      nodes.push(
        <code key={key} className="md-inline-code">
          {token.slice(1, -1)}
        </code>,
      );
    } else if (token.startsWith("**") && token.endsWith("**")) {
      nodes.push(
        <strong key={key}>{renderInline(token.slice(2, -2), `${key}-b`)}</strong>,
      );
    } else if (token.startsWith("*") && token.endsWith("*") && token.length > 2) {
      nodes.push(<em key={key}>{token.slice(1, -1)}</em>);
    } else if (token.startsWith("[")) {
      const linkMatch = token.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
      if (linkMatch) {
        const href = linkMatch[2];
        const safeHref =
          href.startsWith("http://") ||
          href.startsWith("https://") ||
          href.startsWith("mailto:")
            ? href
            : `https://${href}`;
        nodes.push(
          <a
            key={key}
            href={safeHref}
            target="_blank"
            rel="noreferrer"
            className="md-link"
          >
            {linkMatch[1]}
          </a>,
        );
      } else {
        nodes.push(token);
      }
    } else if (token.includes("@") && !token.startsWith("http")) {
      nodes.push(
        <a key={key} href={`mailto:${token}`} className="md-link">
          {token}
        </a>,
      );
    } else if (token.startsWith("http://") || token.startsWith("https://")) {
      const cleaned = token.replace(/[.,;:!?]+$/, "");
      const trailing = token.slice(cleaned.length);
      nodes.push(
        <a
          key={key}
          href={cleaned}
          target="_blank"
          rel="noreferrer"
          className="md-link"
        >
          {cleaned}
        </a>,
      );
      if (trailing) nodes.push(trailing);
    } else if (token.includes("kitebase.example")) {
      nodes.push(
        <a
          key={key}
          href={`https://${token}`}
          target="_blank"
          rel="noreferrer"
          className="md-link"
        >
          {token}
        </a>,
      );
    } else {
      nodes.push(token);
    }

    lastIndex = tokenRe.lastIndex;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }
  return nodes;
}

type Block =
  | { type: "paragraph"; lines: string[] }
  | { type: "ul"; items: string[] }
  | { type: "ol"; items: string[] };

function parseBlocks(text: string): Block[] {
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const raw = lines[i];
    const trimmed = raw.trim();

    if (!trimmed) {
      i++;
      continue;
    }

    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^[-*•]\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^[-*•]\s+/, ""));
        i++;
      }
      blocks.push({ type: "ul", items });
      continue;
    }

    if (/^\d+\.\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+\.\s+/, ""));
        i++;
      }
      blocks.push({ type: "ol", items });
      continue;
    }

    const paraLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+\.\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].replace(/^#{1,6}\s+/, ""));
      i++;
    }
    blocks.push({ type: "paragraph", lines: paraLines });
  }

  return blocks;
}

export const MarkdownText: React.FC<MarkdownTextProps> = ({ text }) => {
  const blocks = parseBlocks(text);

  return (
    <div className="md-content">
      {blocks.map((block, bIdx) => {
        if (block.type === "ul") {
          return (
            <ul key={bIdx} className="md-list">
              {block.items.map((item, iIdx) => (
                <li key={iIdx}>{renderInline(item, `ul-${bIdx}-${iIdx}`)}</li>
              ))}
            </ul>
          );
        }
        if (block.type === "ol") {
          return (
            <ol key={bIdx} className="md-list md-ordered">
              {block.items.map((item, iIdx) => (
                <li key={iIdx}>{renderInline(item, `ol-${bIdx}-${iIdx}`)}</li>
              ))}
            </ol>
          );
        }
        return (
          <p key={bIdx} className="md-paragraph">
            {block.lines.map((line, lIdx) => (
              <React.Fragment key={lIdx}>
                {lIdx > 0 && <br />}
                {renderInline(line, `p-${bIdx}-${lIdx}`)}
              </React.Fragment>
            ))}
          </p>
        );
      })}
    </div>
  );
};
