import React from "react";

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  // Matches: `code`, **bold**, [label](url), emails, https:// URLs, or kitebase.example/... domains
  const tokenRegex =
    /(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|https?:\/\/[^\s)<>]+|(?:app|status|developers)?\.?kitebase\.example(?:\/[^\s.,;)<>]*)?)/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = tokenRegex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }
    const token = match[0];
    const key = `${keyPrefix}-${idx++}`;

    if (token.startsWith("`") && token.endsWith("`")) {
      nodes.push(
        <code className="kb-inline-code" key={key}>
          {token.slice(1, -1)}
        </code>,
      );
    } else if (token.startsWith("**") && token.endsWith("**")) {
      nodes.push(
        <strong key={key}>{renderInline(token.slice(2, -2), `${key}-b`)}</strong>,
      );
    } else if (token.startsWith("[")) {
      const linkMatch = token.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
      if (linkMatch) {
        const [, label, href] = linkMatch;
        nodes.push(
          <a
            className="kb-link"
            href={href}
            target="_blank"
            rel="noopener noreferrer"
            key={key}
          >
            {label}
          </a>,
        );
      } else {
        nodes.push(token);
      }
    } else if (token.includes("@") && !token.startsWith("http")) {
      nodes.push(
        <a className="kb-link" href={`mailto:${token}`} key={key}>
          {token}
        </a>,
      );
    } else {
      const href = token.startsWith("http") ? token : `https://${token}`;
      nodes.push(
        <a
          className="kb-link"
          href={href}
          target="_blank"
          rel="noopener noreferrer"
          key={key}
        >
          {token}
        </a>,
      );
    }

    lastIndex = match.index + token.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export function MarkdownContent({ content }: { content: string }) {
  const lines = content.replace(/\r\n/g, "\n").split("\n");
  const blocks: React.ReactNode[] = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();

    if (!trimmed) {
      i++;
      continue;
    }

    // Unordered list
    if (/^[-*•]\s+/.test(trimmed)) {
      const items: React.ReactNode[] = [];
      const start = i;
      while (i < lines.length && /^[-*•]\s+/.test(lines[i].trim())) {
        const itemText = lines[i].trim().replace(/^[-*•]\s+/, "");
        items.push(<li key={`li-${i}`}>{renderInline(itemText, `ul-${i}`)}</li>);
        i++;
      }
      blocks.push(
        <ul className="kb-list" key={`ul-${start}`}>
          {items}
        </ul>,
      );
      continue;
    }

    // Ordered list
    if (/^\d+\.\s+/.test(trimmed)) {
      const items: React.ReactNode[] = [];
      const start = i;
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        const itemText = lines[i].trim().replace(/^\d+\.\s+/, "");
        items.push(<li key={`oli-${i}`}>{renderInline(itemText, `ol-${i}`)}</li>);
        i++;
      }
      blocks.push(
        <ol className="kb-list kb-list-ordered" key={`ol-${start}`}>
          {items}
        </ol>,
      );
      continue;
    }

    // Heading lines
    const headingMatch = trimmed.match(/^#{1,4}\s+(.+)$/);
    if (headingMatch) {
      blocks.push(
        <p className="kb-heading" key={`h-${i}`}>
          {renderInline(headingMatch[1], `h-${i}`)}
        </p>,
      );
      i++;
      continue;
    }

    // Paragraph (combine consecutive non-empty non-list lines)
    const paraLines: string[] = [];
    const start = i;
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+\.\s+/.test(lines[i].trim()) &&
      !/^#{1,4}\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].trim());
      i++;
    }
    blocks.push(
      <p className="kb-paragraph" key={`p-${start}`}>
        {renderInline(paraLines.join(" "), `p-${start}`)}
      </p>,
    );
  }

  return <div className="kb-markdown">{blocks}</div>;
}
