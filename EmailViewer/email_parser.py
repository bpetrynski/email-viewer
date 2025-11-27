#!/usr/bin/env python3
"""
Email parser that extracts content from EML files.
Outputs JSON with email headers, body, and attachment info.
Handles inline images by embedding them as data URIs.
"""

import sys
import email
import email.policy
import json
import base64
import os
import re
from email.header import decode_header
from email.utils import parsedate_to_datetime

def decode_header_value(value):
    """Decode RFC 2047 encoded header."""
    if value is None:
        return ""
    
    decoded_parts = []
    for part, charset in decode_header(value):
        if isinstance(part, bytes):
            try:
                decoded_parts.append(part.decode(charset or 'utf-8', errors='replace'))
            except (LookupError, UnicodeDecodeError):
                decoded_parts.append(part.decode('utf-8', errors='replace'))
        else:
            decoded_parts.append(part)
    
    return ''.join(decoded_parts)

def get_content_id(part):
    """Extract Content-ID from a MIME part."""
    content_id = part.get("Content-ID", "")
    if content_id:
        # Remove angle brackets
        content_id = content_id.strip("<>")
    return content_id

def get_body_and_attachments(msg):
    """Extract body content and attachments from email message."""
    plain_body = ""
    html_body = ""
    attachments = []
    inline_images = {}  # Map Content-ID to base64 data URI
    
    if msg.is_multipart():
        for part in msg.walk():
            content_type = part.get_content_type()
            content_disposition = str(part.get("Content-Disposition", ""))
            content_id = get_content_id(part)
            
            # Skip multipart containers
            if part.is_multipart():
                continue
            
            # Check if it's an inline image
            if content_type.startswith("image/") and content_id:
                payload = part.get_payload(decode=True)
                if payload:
                    b64_data = base64.b64encode(payload).decode('ascii')
                    data_uri = f"data:{content_type};base64,{b64_data}"
                    inline_images[content_id] = data_uri
                    # Also map without the full content-id for flexibility
                    if '@' in content_id:
                        short_id = content_id.split('@')[0]
                        inline_images[short_id] = data_uri
                    
                    # Also add inline images to attachments so they appear in the attachments bar
                    filename = part.get_filename()
                    if filename:
                        filename = decode_header_value(filename)
                    else:
                        # Generate a filename from content-id or mime type
                        ext = content_type.split('/')[-1]
                        if ext == 'jpeg':
                            ext = 'jpg'
                        filename = f"inline_image_{len(attachments) + 1}.{ext}"
                    
                    attachments.append({
                        "filename": filename,
                        "mimeType": content_type,
                        "size": len(payload),
                        "data": b64_data  # Already base64 encoded
                    })
                continue
            
            # Check if it's an attachment
            is_attachment = "attachment" in content_disposition
            has_filename = part.get_filename() is not None
            is_inline_disposition = "inline" in content_disposition
            
            if is_attachment or (has_filename and not content_type.startswith("text/") and not is_inline_disposition):
                filename = part.get_filename()
                if filename:
                    filename = decode_header_value(filename)
                else:
                    filename = f"attachment_{len(attachments) + 1}"
                
                payload = part.get_payload(decode=True)
                if payload:
                    attachments.append({
                        "filename": filename,
                        "mimeType": content_type,
                        "size": len(payload),
                        "data": base64.b64encode(payload).decode('ascii')
                    })
            elif content_type == "text/plain" and not plain_body:
                payload = part.get_payload(decode=True)
                if payload:
                    charset = part.get_content_charset() or 'utf-8'
                    try:
                        plain_body = payload.decode(charset, errors='replace')
                    except (LookupError, UnicodeDecodeError):
                        plain_body = payload.decode('utf-8', errors='replace')
            elif content_type == "text/html" and not html_body:
                payload = part.get_payload(decode=True)
                if payload:
                    charset = part.get_content_charset() or 'utf-8'
                    try:
                        html_body = payload.decode(charset, errors='replace')
                    except (LookupError, UnicodeDecodeError):
                        html_body = payload.decode('utf-8', errors='replace')
    else:
        # Single part message
        content_type = msg.get_content_type()
        payload = msg.get_payload(decode=True)
        if payload:
            charset = msg.get_content_charset() or 'utf-8'
            try:
                text = payload.decode(charset, errors='replace')
            except (LookupError, UnicodeDecodeError):
                text = payload.decode('utf-8', errors='replace')
            
            if content_type == "text/html":
                html_body = text
            else:
                plain_body = text
    
    # Replace cid: references with data URIs in HTML
    if html_body and inline_images:
        html_body = replace_cid_references(html_body, inline_images)
    
    return plain_body, html_body, attachments

def replace_cid_references(html, inline_images):
    """Replace cid: references in HTML with data URIs."""
    
    def replace_cid(match):
        cid = match.group(1)
        # Try exact match first
        if cid in inline_images:
            return f'src="{inline_images[cid]}"'
        # Try without angle brackets
        cid_clean = cid.strip("<>")
        if cid_clean in inline_images:
            return f'src="{inline_images[cid_clean]}"'
        # Try partial match (before @)
        if '@' in cid_clean:
            short_cid = cid_clean.split('@')[0]
            if short_cid in inline_images:
                return f'src="{inline_images[short_cid]}"'
        # Return original if no match
        return match.group(0)
    
    # Match src="cid:..." or src='cid:...'
    html = re.sub(r'src=["\']cid:([^"\']+)["\']', replace_cid, html, flags=re.IGNORECASE)
    
    # Also handle background attributes
    html = re.sub(r'background=["\']cid:([^"\']+)["\']', 
                  lambda m: f'background="{inline_images.get(m.group(1).strip("<>"), "cid:" + m.group(1))}"',
                  html, flags=re.IGNORECASE)
    
    return html

def clean_raw_message(raw_text):
    """Remove large base64 blocks from raw message for display."""
    lines = raw_text.split('\n')
    result_lines = []
    in_base64_block = False
    base64_line_count = 0
    
    for line in lines:
        # Check if this looks like a base64 line (76 chars of base64 alphabet)
        stripped = line.strip()
        is_base64_line = (len(stripped) >= 60 and 
                         len(stripped) <= 80 and 
                         all(c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=' for c in stripped))
        
        if is_base64_line:
            if not in_base64_block:
                in_base64_block = True
                base64_line_count = 1
            else:
                base64_line_count += 1
            
            # After seeing a few base64 lines, add placeholder
            if base64_line_count == 3:
                result_lines.append('[... base64 encoded data ...]')
        else:
            in_base64_block = False
            base64_line_count = 0
            result_lines.append(line)
    
    return '\n'.join(result_lines)

def parse_email(file_path):
    """Parse an EML file and return structured data."""
    # Read raw message first
    with open(file_path, 'rb') as f:
        raw_bytes = f.read()
    
    # Decode raw message for display
    try:
        raw_text = raw_bytes.decode('utf-8', errors='replace')
    except:
        raw_text = raw_bytes.decode('latin-1', errors='replace')
    
    # Clean the raw message (remove base64 blocks)
    raw_message = clean_raw_message(raw_text)
    
    # Parse the message
    msg = email.message_from_bytes(raw_bytes, policy=email.policy.default)
    
    # Extract headers
    from_header = decode_header_value(msg.get('From', ''))
    to_header = decode_header_value(msg.get('To', ''))
    cc_header = decode_header_value(msg.get('Cc', ''))
    subject = decode_header_value(msg.get('Subject', ''))
    date_str = msg.get('Date', '')
    
    # Parse date
    date_iso = None
    if date_str:
        try:
            dt = parsedate_to_datetime(date_str)
            date_iso = dt.isoformat()
        except:
            pass
    
    # Get body and attachments
    plain_body, html_body, attachments = get_body_and_attachments(msg)
    
    result = {
        "from": from_header,
        "to": to_header,
        "cc": cc_header,
        "subject": subject,
        "date": date_str,
        "dateISO": date_iso,
        "body": plain_body,
        "htmlBody": html_body,
        "rawMessage": raw_message,
        "attachments": attachments
    }
    
    return result

def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No file path provided"}))
        sys.exit(1)
    
    file_path = sys.argv[1]
    
    if not os.path.exists(file_path):
        print(json.dumps({"error": f"File not found: {file_path}"}))
        sys.exit(1)
    
    try:
        result = parse_email(file_path)
        print(json.dumps(result, ensure_ascii=False))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
