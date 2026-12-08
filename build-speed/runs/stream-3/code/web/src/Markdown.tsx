import React from 'react';

function renderInline(text: string, keyPrefix: string): React.ReactNode[] {
  const nodes: React.ReactNode[] = [];
  // Match inline code, markdown links, bold, italic, bare URLs, or email addresses
  const pattern =
    /(`[^`]+`|\[[^\]]+\]\((?:https?:\/\/|mailto:)[^)]+\)|\*\*[^*]+\*\*|\*[^*\n]+\*|https?:\/\/[^\s)<>]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/g;

  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = pattern.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const token = match[0];
    const key = `${keyPrefix}-${idx++}`;

    if (token.startsWith('`') && token.endsWith('`')) {
      nodes.push(
        <code key={key} className="md-inline-code">
          {token.slice(1, -1)}
        </code>,
      );
    } else if (token.startsWith('[')) {
      const linkMatch = /^\[([^\]]+)\]\(([^)]+)\)$/.exec(token);
      if (linkMatch) {
        const [, label, href] = linkMatch;
        const isExternal = href.startsWith('http');
        nodes.push(
          <a
            key={key}
            href={href}
            className="md-link"
            target={isExternal ? '_blank' : undefined}
            rel={isExternal ? 'noopener noreferrer' : undefined}
          >
            {renderInline(label, `${key}-l`)}
          </a>,
        );
      } else {
        nodes.push(token);
      }
    } else if (token.startsWith('**') && token.endsWith('**')) {
      nodes.push(
        <strong key={key}>{renderInline(token.slice(2, -2), `${key}-b`)}</strong>,
      );
    } else if (token.startsWith('*') && token.endsWith('*')) {
      nodes.push(
        <em key={key}>{renderInline(token.slice(1, -1), `${key}-i`)}</em>,
      );
    } else if (token.startsWith('http://') || token.startsWith('https://')) {
      const cleaned = token.replace(/[.,;:!?]+$/, '');
      const trailing = token.slice(cleaned.length);
      nodes.push(
        <a
          key={key}
          href={cleaned}
          className="md-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          {cleaned}
        </a>,
      );
      if (trailing) nodes.push(trailing);
    } else if (token.includes('@')) {
      const cleaned = token.replace(/[.,;:!?]+$/, '');
      const trailing = token.slice(cleaned.length);
      nodes.push(
        <a key={key} href={`mailto:${cleaned}`} className="md-link">
          {cleaned}
        </a>,
      );
      if (trailing) nodes.push(trailing);
    } else {
      nodes.push(token);
    }

    lastIndex = match.index + token.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export function Markdown({ content }: { content: string }) {
  const lines = content.replace(/\r\n/g, '\n').split('\n');
  const blocks: React.ReactNode[] = [];
  let i = 0;
  let blockKey = 0;

  while (i < lines.length) {
    const line = lines[i];

    if (!line.trim()) {
      i++;
      continue;
    }

    // Unordered list
    if (/^\s*[-*•]\s+/.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^\s*[-*•]\s+/.test(lines[i])) {
        items.push(lines[i].replace(/^\s*[-*•]\s+/, ''));
        i++;
      }
      const key = `ul-${blockKey++}`;
      blocks.push(
        <ul key={key} className="md-list md-ul">
          {items.map((item, idx) => (
            <li key={`${key}-${idx}`}>{renderInline(item, `${key}-${idx}`)}</li>
          ))}
        </ul>,
      );
      continue;
    }

    // Ordered list
    if (/^\s*\d+[.)]\s+/.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^\s*\d+[.)]\s+/.test(lines[i])) {
        items.push(lines[i].replace(/^\s*\d+[.)]\s+/, ''));
        i++;
      }
      const key = `ol-${blockKey++}`;
      blocks.push(
        <ol key={key} className="md-list md-ol">
          {items.map((item, idx) => (
            <li key={`${key}-${idx}`}>{renderInline(item, `${key}-${idx}`)}</li>
          ))}
        </ol>,
      );
      continue;
    }

    // Headings
    const headingMatch = /^(#{1,3})\s+(.+)$/.exec(line.trim());
    if (headingMatch) {
      const key = `h-${blockKey++}`;
      blocks.push(
        <p key={key} className="md-heading">
          {renderInline(headingMatch[2], key)}
        </p>,
      );
      i++;
      continue;
    }

    // Paragraph (join contiguous non-empty, non-list lines)
    const paraLines: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() &&
      !/^\s*[-*•]\s+/.test(lines[i]) &&
      !/^\s*\d+[.)]\s+/.test(lines[i]) &&
      !/^#{1,3}\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i]);
      i++;
    }
    const key = `p-${blockKey++}`;
    blocks.push(
      <p key={key} className="md-paragraph">
        {paraLines.map((pl, idx) => (
          <React.Fragment key={`${key}-l-${idx}`}>
            {idx > 0 && <br />}
            {renderInline(pl, `${key}-${idx}`)}
          </React.Fragment>
        ))}
      </p>,
    );
  }

  return <div className="md-content">{blocks}</div>;
}
