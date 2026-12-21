import React from "react";

interface MarkdownTextProps {
  text: string;
}

type Block =
  | { type: "paragraph"; lines: string[] }
  | { type: "ul"; items: string[] }
  | { type: "ol"; items: string[] }
  | { type: "heading"; text: string };

function parseBlocks(raw: string): Block[] {
  const lines = raw.replace(/\r\n/g, "\n").split("\n");
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const trimmed = lines[i].trim();
    if (!trimmed) {
      i++;
      continue;
    }

    const headingMatch = trimmed.match(/^#{1,4}\s+(.+)$/);
    if (headingMatch) {
      blocks.push({ type: "heading", text: headingMatch[1].trim() });
      i++;
      continue;
    }

    if (/^[-*•]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length) {
        const line = lines[i].trim();
        const m = line.match(/^[-*•]\s+(.+)$/);
        if (m) {
          items.push(m[1]);
          i++;
        } else if (line && !/^\d+\.\s+/.test(line) && !/^#{1,4}\s+/.test(line) && lines[i].startsWith("  ")) {
          if (items.length > 0) {
            items[items.length - 1] += " " + line;
          }
          i++;
        } else {
          break;
        }
      }
      blocks.push({ type: "ul", items });
      continue;
    }

    if (/^\d+\.\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length) {
        const line = lines[i].trim();
        const m = line.match(/^\d+\.\s+(.+)$/);
        if (m) {
          items.push(m[1]);
          i++;
        } else if (line && !/^[-*•]\s+/.test(line) && !/^#{1,4}\s+/.test(line) && lines[i].startsWith("  ")) {
          if (items.length > 0) {
            items[items.length - 1] += " " + line;
          }
          i++;
        } else {
          break;
        }
      }
      blocks.push({ type: "ol", items });
      continue;
    }

    const paragraphLines: string[] = [];
    while (i < lines.length) {
      const line = lines[i].trim();
      if (
        !line ||
        /^#{1,4}\s+/.test(line) ||
        /^[-*•]\s+/.test(line) ||
        /^\d+\.\s+/.test(line)
      ) {
        break;
      }
      paragraphLines.push(line);
      i++;
    }
    if (paragraphLines.length > 0) {
      blocks.push({ type: "paragraph", lines: paragraphLines });
    }
  }

  return blocks;
}

function normalizeHref(href: string): string {
  const trimmed = href.trim();
  if (/^https?:\/\//i.test(trimmed) || /^mailto:/i.test(trimmed)) {
    return trimmed;
  }
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(trimmed)) {
    return `mailto:${trimmed}`;
  }
  return `https://${trimmed}`;
}

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  const tokenRegex =
    /`([^`]+)`|\[([^\]]+)\]\(([^)\s]+)\)|\*\*([^*]+)\*\*|\*([^*]+)\*|(https?:\/\/[^\s<>()]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|kitebase\.example(?:\/[^\s<>().,;:!?]*)?)/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let partIdx = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const key = `${keyPrefix}-${partIdx++}`;

    if (match[1] !== undefined) {
      nodes.push(
        <code key={key} className="md-code">
          {match[1]}
        </code>,
      );
    } else if (match[2] !== undefined && match[3] !== undefined) {
      const href = normalizeHref(match[3]);
      const isMail = href.startsWith("mailto:");
      nodes.push(
        <a
          key={key}
          href={href}
          className="md-link"
          target={isMail ? undefined : "_blank"}
          rel={isMail ? undefined : "noopener noreferrer"}
        >
          {renderInline(match[2], `${key}-lbl`)}
        </a>,
      );
    } else if (match[4] !== undefined) {
      nodes.push(
        <strong key={key}>{renderInline(match[4], `${key}-b`)}</strong>,
      );
    } else if (match[5] !== undefined) {
      nodes.push(<em key={key}>{renderInline(match[5], `${key}-i`)}</em>);
    } else if (match[6] !== undefined) {
      let rawLink = match[6];
      let trailing = "";
      while (/[.,;:!?]$/.test(rawLink)) {
        trailing = rawLink.slice(-1) + trailing;
        rawLink = rawLink.slice(0, -1);
      }
      const href = normalizeHref(rawLink);
      const isMail = href.startsWith("mailto:");
      nodes.push(
        <React.Fragment key={key}>
          <a
            href={href}
            className="md-link"
            target={isMail ? undefined : "_blank"}
            rel={isMail ? undefined : "noopener noreferrer"}
          >
            {rawLink}
          </a>
          {trailing}
        </React.Fragment>,
      );
    }

    lastIndex = tokenRegex.lastIndex;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export const MarkdownText: React.FC<MarkdownTextProps> = ({ text }) => {
  const blocks = parseBlocks(text);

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
          <p key={idx} className="md-p">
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
};
