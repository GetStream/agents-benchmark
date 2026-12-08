import React from 'react';

const INLINE_PATTERN_SOURCE =
  '(`[^`]+`|\\*\\*[^*]+\\*\\*|\\[[^\\]]+\\]\\([^)]+\\)|https?:\\/\\/[^\\s)>,]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}|(?:[a-zA-Z0-9-]+\\.)*kitebase\\.example(?:\\/[^\\s)>,.]*)?|\\*[^*\\n]+\\*)';

function renderInline(text: string, keyPrefix: string, depth = 0): React.ReactNode[] {
  if (depth > 4) {
    return [text];
  }
  const regex = new RegExp(INLINE_PATTERN_SOURCE, 'g');
  const nodes: React.ReactNode[] = [];
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let idx = 0;

  while ((match = regex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      nodes.push(text.slice(lastIndex, match.index));
    }

    const token = match[0];
    const key = `${keyPrefix}-${idx++}`;

    if (token.startsWith('`') && token.endsWith('`')) {
      nodes.push(
        <code key={key} className="md-inline-code">
          {token.slice(1, -1)}
        </code>
      );
    } else if (token.startsWith('**') && token.endsWith('**')) {
      nodes.push(
        <strong key={key} className="md-strong">
          {renderInline(token.slice(2, -2), `${key}-b`, depth + 1)}
        </strong>
      );
    } else if (token.startsWith('*') && token.endsWith('*')) {
      nodes.push(<em key={key}>{token.slice(1, -1)}</em>);
    } else if (token.startsWith('[')) {
      const linkMatch = token.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
      if (linkMatch) {
        const [, label, rawHref] = linkMatch;
        const href =
          rawHref.includes('@') && !rawHref.startsWith('mailto:') && !rawHref.includes('://')
            ? `mailto:${rawHref}`
            : rawHref;
        nodes.push(
          <a key={key} href={href} target="_blank" rel="noreferrer" className="md-link">
            {label}
          </a>
        );
      } else {
        nodes.push(token);
      }
    } else if (token.includes('@') && !token.startsWith('http')) {
      nodes.push(
        <a key={key} href={`mailto:${token}`} className="md-link">
          {token}
        </a>
      );
    } else if (token.startsWith('http://') || token.startsWith('https://')) {
      nodes.push(
        <a key={key} href={token} target="_blank" rel="noreferrer" className="md-link">
          {token}
        </a>
      );
    } else {
      nodes.push(
        <a key={key} href={`https://${token}`} target="_blank" rel="noreferrer" className="md-link">
          {token}
        </a>
      );
    }

    lastIndex = match.index + token.length;
  }

  if (lastIndex < text.length) {
    nodes.push(text.slice(lastIndex));
  }

  return nodes;
}

export function MarkdownContent({ text }: { text: string }) {
  const lines = text.replace(/\r\n/g, '\n').split('\n');
  const blocks: React.ReactNode[] = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i].trim();

    if (!line) {
      i++;
      continue;
    }

    // Headings
    const headingMatch = line.match(/^#{1,6}\s+(.+)$/);
    if (headingMatch) {
      blocks.push(
        <p key={`h-${i}`} className="md-heading">
          {renderInline(headingMatch[1], `h-${i}`)}
        </p>
      );
      i++;
      continue;
    }

    // Unordered list
    if (/^[-*•]\s+/.test(line)) {
      const items: React.ReactNode[] = [];
      const start = i;
      while (i < lines.length && /^[-*•]\s+/.test(lines[i].trim())) {
        const itemText = lines[i].trim().replace(/^[-*•]\s+/, '');
        items.push(<li key={`ul-${i}`}>{renderInline(itemText, `ul-${i}`)}</li>);
        i++;
      }
      blocks.push(
        <ul key={`ul-block-${start}`} className="md-list md-ul">
          {items}
        </ul>
      );
      continue;
    }

    // Ordered list
    if (/^\d+\.\s+/.test(line)) {
      const items: React.ReactNode[] = [];
      const start = i;
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        const itemText = lines[i].trim().replace(/^\d+\.\s+/, '');
        items.push(<li key={`ol-${i}`}>{renderInline(itemText, `ol-${i}`)}</li>);
        i++;
      }
      blocks.push(
        <ol key={`ol-block-${start}`} className="md-list md-ol">
          {items}
        </ol>
      );
      continue;
    }

    // Paragraph (collect consecutive non-empty, non-list, non-heading lines)
    const paraLines: string[] = [];
    const start = i;
    while (
      i < lines.length &&
      lines[i].trim() !== '' &&
      !/^[-*•]\s+/.test(lines[i].trim()) &&
      !/^\d+\.\s+/.test(lines[i].trim()) &&
      !/^#{1,6}\s+/.test(lines[i].trim())
    ) {
      paraLines.push(lines[i].trim());
      i++;
    }
    blocks.push(
      <p key={`p-${start}`} className="md-p">
        {renderInline(paraLines.join(' '), `p-${start}`)}
      </p>
    );
  }

  return <div className="md-content">{blocks}</div>;
}
