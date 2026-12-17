import React from "react";

// Lightweight, zero-dependency Markdown renderer for support prose:
// paragraphs, bold, italic, inline code, links/emails/bare domains,
// headings, bullet lists, and numbered lists.

const INLINE_TOKEN_SOURCE =
  "(`[^`\\n]+`)|(\\*\\*[^*\\n]+?\\*\\*)|(__[^_\\n]+?__)|(\\[[^\\]]+\\]\\((?:https?:\\/\\/|mailto:)[^)\\s]+\\))|(\\bhttps?:\\/\\/[^\\s<>()]+[^\\s<>().,;:!?'\"])|(\\b[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}\\b)|(\\bkitebase\\.example(?:\\/[^\\s<>().,;:!?'\" ]*)?)|(\\*[^*\\n]+?\\*)";

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  const regex = new RegExp(INLINE_TOKEN_SOURCE, "g");
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let partIdx = 0;

  while ((match = regex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const full = match[0];
    const key = `${keyPrefix}-${partIdx++}`;

    if (match[1]) {
      // Inline code
      nodes.push(
        <code key={key} className="md-inline-code">
          {full.slice(1, -1)}
        </code>,
      );
    } else if (match[2] || match[3]) {
      // Bold
      nodes.push(
        <strong key={key}>{renderInline(full.slice(2, -2), `${key}-b`)}</strong>,
      );
    } else if (match[4]) {
      // Markdown link [label](url)
      const linkMatch = full.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
      if (linkMatch) {
        const [, label, href] = linkMatch;
        nodes.push(
          <a
            key={key}
            href={href}
            className="md-link"
            target={href.startsWith("mailto:") ? undefined : "_blank"}
            rel={href.startsWith("mailto:") ? undefined : "noopener noreferrer"}
          >
            {label}
          </a>,
        );
      } else {
        nodes.push(full);
      }
    } else if (match[5]) {
      // Bare https:// URL
      nodes.push(
        <a
          key={key}
          href={full}
          className="md-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {full}
        </a>,
      );
    } else if (match[6]) {
      // Email address
      nodes.push(
        <a key={key} href={`mailto:${full}`} className="md-link">
          {full}
        </a>,
      );
    } else if (match[7]) {
      // Bare kitebase.example/... URL
      nodes.push(
        <a
          key={key}
          href={`https://${full}`}
          className="md-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {full}
        </a>,
      );
    } else if (match[8]) {
      // Italic
      nodes.push(
        <em key={key}>{renderInline(full.slice(1, -1), `${key}-i`)}</em>,
      );
    }

    lastIndex = match.index + full.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

type Block =
  | { type: "paragraph"; lines: string[] }
  | { type: "heading"; text: string }
  | { type: "ul"; items: string[] }
  | { type: "ol"; items: string[] };

function parseBlocks(markdown: string): Block[] {
  const lines = markdown.replace(/\r\n/g, "\n").split("\n");
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();

    if (!trimmed) {
      i++;
      continue;
    }

    // Heading
    const headingMatch = trimmed.match(/^#{1,6}\s+(.+)$/);
    if (headingMatch) {
      blocks.push({ type: "heading", text: headingMatch[1] });
      i++;
      continue;
    }

    // Bullet list
    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\s*[-*•]\s+/.test(lines[i])) {
        items.push(lines[i].replace(/^\s*[-*•]\s+/, "").trim());
        i++;
      }
      blocks.push({ type: "ul", items });
      continue;
    }

    // Numbered list
    if (/^\d+\.\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\s*\d+\.\s+/.test(lines[i])) {
        items.push(lines[i].replace(/^\s*\d+\.\s+/, "").trim());
        i++;
      }
      blocks.push({ type: "ol", items });
      continue;
    }

    // Paragraph (collect consecutive non-empty plain lines)
    const pLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^#{1,6}\s+/.test(lines[i].trim()) &&
      !/^\s*[-*•]\s+/.test(lines[i]) &&
      !/^\s*\d+\.\s+/.test(lines[i])
    ) {
      pLines.push(lines[i].trim());
      i++;
    }
    if (pLines.length > 0) {
      blocks.push({ type: "paragraph", lines: pLines });
    }
  }

  return blocks;
}

export function Markdown({ content }: { content: string }) {
  const blocks = parseBlocks(content);
  return (
    <div className="md-body">
      {blocks.map((block, idx) => {
        if (block.type === "heading") {
          return (
            <p key={idx} className="md-heading">
              {renderInline(block.text, `h-${idx}`)}
            </p>
          );
        }
        if (block.type === "ul") {
          return (
            <ul key={idx} className="md-list">
              {block.items.map((item, j) => (
                <li key={j}>{renderInline(item, `ul-${idx}-${j}`)}</li>
              ))}
            </ul>
          );
        }
        if (block.type === "ol") {
          return (
            <ol key={idx} className="md-list md-ol">
              {block.items.map((item, j) => (
                <li key={j}>{renderInline(item, `ol-${idx}-${j}`)}</li>
              ))}
            </ol>
          );
        }
        return (
          <p key={idx} className="md-paragraph">
            {block.lines.map((line, j) => (
              <React.Fragment key={j}>
                {j > 0 && <br />}
                {renderInline(line, `p-${idx}-${j}`)}
              </React.Fragment>
            ))}
          </p>
        );
      })}
    </div>
  );
}
