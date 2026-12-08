import React from "react";

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  // Matches: inline code `...`, markdown links [label](url), bold **...**, italic *...*, bare URLs, or emails
  const tokenRegex =
    /(`[^`]+`|\[([^\]]+)\]\((https?:\/\/[^\s)]+|mailto:[^\s)]+)\)|\*\*([^*]+)\*\*|\*([^*\n]+)\*|https?:\/\/[^\s<>()]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/g;

  const nodes: React.ReactNode[] = [];
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const full = match[0];
    const key = `${keyPrefix}-${idx++}`;

    if (full.startsWith("`") && full.endsWith("`")) {
      nodes.push(<code key={key}>{full.slice(1, -1)}</code>);
    } else if (full.startsWith("[")) {
      const label = match[2];
      const href = match[3];
      nodes.push(
        <a key={key} href={href} target="_blank" rel="noreferrer">
          {label}
        </a>,
      );
    } else if (full.startsWith("**") && full.endsWith("**")) {
      nodes.push(<strong key={key}>{renderInline(match[4], `${key}-b`)}</strong>);
    } else if (full.startsWith("*") && full.endsWith("*")) {
      nodes.push(<em key={key}>{match[5]}</em>);
    } else if (full.startsWith("http://") || full.startsWith("https://")) {
      // Trim trailing punctuation from bare URLs
      const cleaned = full.replace(/[.,;:!?)]+$/, "");
      const suffix = full.slice(cleaned.length);
      nodes.push(
        <a key={key} href={cleaned} target="_blank" rel="noreferrer">
          {cleaned}
        </a>,
      );
      if (suffix) {
        nodes.push(suffix);
      }
    } else if (full.includes("@")) {
      nodes.push(
        <a key={key} href={`mailto:${full}`}>
          {full}
        </a>,
      );
    } else {
      nodes.push(full);
    }

    lastIndex = match.index + full.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export function MarkdownMessage({ text }: { text: string }) {
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  const blocks: React.ReactNode[] = [];
  let i = 0;
  let blockIdx = 0;

  while (i < lines.length) {
    const line = lines[i];

    if (line.trim() === "") {
      i++;
      continue;
    }

    // Bullet list
    if (/^\s*[-*•]\s+/.test(line)) {
      const items: React.ReactNode[] = [];
      let itemIdx = 0;
      while (i < lines.length && /^\s*[-*•]\s+/.test(lines[i])) {
        const content = lines[i].replace(/^\s*[-*•]\s+/, "");
        items.push(<li key={`ul-${blockIdx}-${itemIdx++}`}>{renderInline(content, `ul-${blockIdx}-${itemIdx}`)}</li>);
        i++;
      }
      blocks.push(<ul key={`block-${blockIdx++}`}>{items}</ul>);
      continue;
    }

    // Numbered list
    if (/^\s*\d+\.\s+/.test(line)) {
      const items: React.ReactNode[] = [];
      let itemIdx = 0;
      while (i < lines.length && /^\s*\d+\.\s+/.test(lines[i])) {
        const content = lines[i].replace(/^\s*\d+\.\s+/, "");
        items.push(<li key={`ol-${blockIdx}-${itemIdx++}`}>{renderInline(content, `ol-${blockIdx}-${itemIdx}`)}</li>);
        i++;
      }
      blocks.push(<ol key={`block-${blockIdx++}`}>{items}</ol>);
      continue;
    }

    // Heading (render as bold paragraph to keep editorial bubble proportions clean)
    if (/^#{1,6}\s+/.test(line)) {
      const headingText = line.replace(/^#{1,6}\s+/, "");
      blocks.push(
        <p key={`block-${blockIdx++}`}>
          <strong>{renderInline(headingText, `h-${blockIdx}`)}</strong>
        </p>,
      );
      i++;
      continue;
    }

    // Paragraph (group consecutive non-empty plain lines)
    const paraLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^\s*[-*•]\s+/.test(lines[i]) &&
      !/^\s*\d+\.\s+/.test(lines[i]) &&
      !/^#{1,6}\s+/.test(lines[i])
    ) {
      paraLines.push(lines[i]);
      i++;
    }

    blocks.push(
      <p key={`block-${blockIdx++}`}>
        {paraLines.map((pl, idx) => (
          <React.Fragment key={`pl-${idx}`}>
            {idx > 0 && <br />}
            {renderInline(pl, `p-${blockIdx}-${idx}`)}
          </React.Fragment>
        ))}
      </p>,
    );
  }

  return <div className="md-content">{blocks}</div>;
}
