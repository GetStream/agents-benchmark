import React from "react";

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  // Matches: inline code `...`, markdown links [label](url), bold **...**, italic *...*, bare URLs/domains/emails
  const tokenRegex =
    /`([^`]+)`|\[([^\]]+)\]\((https?:\/\/[^\s)]+|mailto:[^\s)]+)\)|\*\*([^*]+)\*\*|\*([^*]+)\*|(https?:\/\/[^\s<>()]+)|([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})|\b([a-zA-Z0-9-]+\.kitebase\.example(?:\/[^\s.,;:!?)]*)?|kitebase\.example(?:\/[^\s.,;:!?)]*)?)/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const key = `${keyPrefix}-${idx++}`;
    if (match[1] !== undefined) {
      nodes.push(
        <code key={key} className="kb-inline-code">
          {match[1]}
        </code>,
      );
    } else if (match[2] !== undefined && match[3] !== undefined) {
      nodes.push(
        <a
          key={key}
          href={match[3]}
          className="kb-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {match[2]}
        </a>,
      );
    } else if (match[4] !== undefined) {
      nodes.push(
        <strong key={key} className="kb-strong">
          {renderInline(match[4], `${key}-b`)}
        </strong>,
      );
    } else if (match[5] !== undefined) {
      nodes.push(<em key={key}>{renderInline(match[5], `${key}-i`)}</em>);
    } else if (match[6] !== undefined) {
      const cleaned = match[6].replace(/[.,;:!?)]+$/, "");
      const trailing = match[6].slice(cleaned.length);
      nodes.push(
        <a
          key={key}
          href={cleaned}
          className="kb-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {cleaned}
        </a>,
      );
      if (trailing) nodes.push(trailing);
    } else if (match[7] !== undefined) {
      nodes.push(
        <a key={key} href={`mailto:${match[7]}`} className="kb-link">
          {match[7]}
        </a>,
      );
    } else if (match[8] !== undefined) {
      nodes.push(
        <a
          key={key}
          href={`https://${match[8]}`}
          className="kb-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {match[8]}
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
  | { type: "ul"; items: string[] }
  | { type: "ol"; items: string[] }
  | { type: "heading"; text: string };

function parseBlocks(markdown: string): Block[] {
  const lines = markdown.replace(/\r\n/g, "\n").split("\n");
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const rawLine = lines[i];
    const trimmed = rawLine.trim();

    if (trimmed === "") {
      i++;
      continue;
    }

    const headingMatch = trimmed.match(/^#{1,6}\s+(.+)$/);
    if (headingMatch) {
      blocks.push({ type: "heading", text: headingMatch[1] });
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

    if (/^\d+[.)]\s+/.test(trimmed)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+[.)]\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+[.)]\s+/, ""));
        i++;
      }
      blocks.push({ type: "ol", items });
      continue;
    }

    const paraLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^#{1,6}\s+/.test(lines[i].trim()) &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+[.)]\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].trim());
      i++;
    }
    blocks.push({ type: "paragraph", lines: paraLines });
  }

  return blocks;
}

export const MarkdownContent: React.FC<{ content: string }> = ({ content }) => {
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
              {block.items.map((item, iIdx) => (
                <li key={iIdx}>{renderInline(item, `ul-${bIdx}-${iIdx}`)}</li>
              ))}
            </ul>
          );
        }
        if (block.type === "ol") {
          return (
            <ol key={bIdx} className="kb-md-list kb-md-ol">
              {block.items.map((item, iIdx) => (
                <li key={iIdx}>{renderInline(item, `ol-${bIdx}-${iIdx}`)}</li>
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
