import React from "react";

interface MarkdownMessageProps {
  content: string;
}

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  // Matches: double/single inline code, markdown link, bold (** or __), italic (*), email, bare https/http URL, bare kitebase.example/... URL
  const tokenRegex =
    /(``[^`\n]+``)|(`[^`\n]+`)|(\[([^\]]+)\]\((https?:\/\/[^\s)]+|mailto:[^\s)]+)\))|(\*\*((?:(?!\*\*).)+)\*\*)|(__((?:(?!__).)+)__)|(\*([^*\n]+)\*)|([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})|(https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"])|(\b(?:[a-z0-9-]+\.)?kitebase\.example(?:\/[^\s<>().,;:!?'"]*)?)/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const key = `${keyPrefix}-${idx++}`;
    if (match[1]) {
      // Double-backtick inline code
      nodes.push(
        <code key={key} className="kb-inline-code">
          {match[1].slice(2, -2).trim()}
        </code>,
      );
    } else if (match[2]) {
      // Single-backtick inline code
      nodes.push(
        <code key={key} className="kb-inline-code">
          {match[2].slice(1, -1)}
        </code>,
      );
    } else if (match[3]) {
      // Markdown link
      const label = match[4];
      const href = match[5];
      const isMail = href.startsWith("mailto:");
      nodes.push(
        <a
          key={key}
          href={href}
          className="kb-link"
          target={isMail ? undefined : "_blank"}
          rel={isMail ? undefined : "noopener noreferrer"}
        >
          {renderInline(label, `${key}-l`)}
        </a>,
      );
    } else if (match[6]) {
      // **bold**
      nodes.push(
        <strong key={key} className="kb-strong">
          {renderInline(match[7], `${key}-b`)}
        </strong>,
      );
    } else if (match[8]) {
      // __bold__
      nodes.push(
        <strong key={key} className="kb-strong">
          {renderInline(match[9], `${key}-b2`)}
        </strong>,
      );
    } else if (match[10]) {
      // *italic*
      nodes.push(<em key={key}>{renderInline(match[11], `${key}-i`)}</em>);
    } else if (match[12]) {
      // email
      const email = match[12];
      nodes.push(
        <a key={key} href={`mailto:${email}`} className="kb-link">
          {email}
        </a>,
      );
    } else if (match[13]) {
      // bare https URL
      const url = match[13];
      nodes.push(
        <a
          key={key}
          href={url}
          className="kb-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {url}
        </a>,
      );
    } else if (match[14]) {
      // bare kitebase.example domain/path
      const bare = match[14];
      nodes.push(
        <a
          key={key}
          href={`https://${bare}`}
          className="kb-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {bare}
        </a>,
      );
    }

    lastIndex = tokenRegex.lastIndex;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

type Block =
  | { type: "paragraph"; lines: string[] }
  | { type: "heading"; level: number; text: string }
  | { type: "ul"; items: string[] }
  | { type: "ol"; items: string[] };

function parseBlocks(markdown: string): Block[] {
  const lines = markdown.replace(/\r\n/g, "\n").split("\n");
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const rawLine = lines[i];
    const trimmed = rawLine.trim();

    if (!trimmed) {
      i++;
      continue;
    }

    // Heading
    const headingMatch = trimmed.match(/^(#{1,4})\s+(.+)$/);
    if (headingMatch) {
      blocks.push({
        type: "heading",
        level: headingMatch[1].length,
        text: headingMatch[2],
      });
      i++;
      continue;
    }

    // Unordered list
    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length) {
        const t = lines[i].trim();
        const m = t.match(/^[-*•]\s+(.*)$/);
        if (m) {
          items.push(m[1]);
          i++;
        } else if (t && /^\s{2,}/.test(lines[i]) && items.length > 0) {
          items[items.length - 1] += " " + t;
          i++;
        } else {
          break;
        }
      }
      blocks.push({ type: "ul", items });
      continue;
    }

    // Ordered list
    if (/^\d+[.)]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length) {
        const t = lines[i].trim();
        const m = t.match(/^\d+[.)]\s+(.*)$/);
        if (m) {
          items.push(m[1]);
          i++;
        } else if (t && /^\s{2,}/.test(lines[i]) && items.length > 0) {
          items[items.length - 1] += " " + t;
          i++;
        } else {
          break;
        }
      }
      blocks.push({ type: "ol", items });
      continue;
    }

    // Paragraph
    const paraLines: string[] = [];
    while (i < lines.length) {
      const t = lines[i].trim();
      if (
        !t ||
        /^#{1,4}\s+/.test(t) ||
        /^[-*•]\s+/.test(t) ||
        /^\d+[.)]\s+/.test(t)
      ) {
        break;
      }
      paraLines.push(t);
      i++;
    }
    if (paraLines.length > 0) {
      blocks.push({ type: "paragraph", lines: paraLines });
    }
  }

  return blocks;
}

export const MarkdownMessage: React.FC<MarkdownMessageProps> = ({ content }) => {
  const blocks = parseBlocks(content);

  return (
    <div className="kb-markdown">
      {blocks.map((block, bIdx) => {
        if (block.type === "heading") {
          return (
            <p key={bIdx} className="kb-md-heading">
              {renderInline(block.text, `h-${bIdx}`)}
            </p>
          );
        }
        if (block.type === "ul") {
          return (
            <ul key={bIdx} className="kb-md-list kb-md-ul">
              {block.items.map((item, idx) => (
                <li key={idx}>{renderInline(item, `ul-${bIdx}-${idx}`)}</li>
              ))}
            </ul>
          );
        }
        if (block.type === "ol") {
          return (
            <ol key={bIdx} className="kb-md-list kb-md-ol">
              {block.items.map((item, idx) => (
                <li key={idx}>{renderInline(item, `ol-${bIdx}-${idx}`)}</li>
              ))}
            </ol>
          );
        }
        return (
          <p key={bIdx} className="kb-md-p">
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
