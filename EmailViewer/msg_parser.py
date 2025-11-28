#!/usr/bin/env python3
"""
MSG (Outlook) file parser.
Uses olefile to parse the OLE compound document structure.
"""

import sys
import json
import os
import re
import base64
import struct
from datetime import datetime, timezone

try:
    import olefile
    HAS_OLEFILE = True
except ImportError:
    HAS_OLEFILE = False

# MSG property IDs
PID_TAG_SUBJECT = 0x0037
PID_TAG_BODY = 0x1000
PID_TAG_HTML = 0x1013
PID_TAG_SENDER_NAME = 0x0C1A
PID_TAG_SENDER_EMAIL = 0x0C1F
PID_TAG_DISPLAY_TO = 0x0E04
PID_TAG_DISPLAY_CC = 0x0E03
PID_TAG_MESSAGE_DELIVERY_TIME = 0x0E06
PID_TAG_ATTACH_FILENAME = 0x3704
PID_TAG_ATTACH_LONG_FILENAME = 0x3707
PID_TAG_ATTACH_DATA = 0x3701
PID_TAG_ATTACH_MIME_TAG = 0x370E

def parse_msg_properties(ole, prefix=""):
    """Parse properties from MSG file."""
    props = {}
    
    # Try to read __properties_version1.0 stream
    props_stream = f"{prefix}__properties_version1.0"
    if ole.exists(props_stream):
        try:
            data = ole.openstream(props_stream).read()
            # Skip header (32 bytes for root, 8 for attachments/recipients)
            offset = 32 if prefix == "" else 8
            
            while offset + 16 <= len(data):
                prop_tag = struct.unpack('<H', data[offset:offset+2])[0]
                prop_type = struct.unpack('<H', data[offset+2:offset+4])[0]
                
                # Read value based on type
                if prop_type == 0x001F:  # Unicode string
                    props[prop_tag] = ("unicode", None)
                elif prop_type == 0x001E:  # ASCII string
                    props[prop_tag] = ("ascii", None)
                elif prop_type == 0x0102:  # Binary
                    props[prop_tag] = ("binary", None)
                elif prop_type == 0x0040:  # Systime
                    value = struct.unpack('<Q', data[offset+8:offset+16])[0]
                    props[prop_tag] = ("time", value)
                
                offset += 16
        except:
            pass
    
    return props

def get_codepage(ole):
    """Get the message codepage from MSG properties."""
    # Try to read codepage from properties stream
    # 0x3FFD = PR_MESSAGE_CODEPAGE
    # 0x3FDE = PR_INTERNET_CPID
    try:
        props_stream = "__properties_version1.0"
        if ole.exists(props_stream):
            data = ole.openstream(props_stream).read()
            offset = 32  # Skip header
            while offset + 16 <= len(data):
                prop_tag = struct.unpack('<H', data[offset:offset+2])[0]
                prop_type = struct.unpack('<H', data[offset+2:offset+4])[0]
                if prop_tag in (0x3FFD, 0x3FDE) and prop_type == 0x0003:  # PT_LONG
                    codepage = struct.unpack('<I', data[offset+8:offset+12])[0]
                    return codepage
                offset += 16
    except:
        pass
    return None

def codepage_to_encoding(codepage):
    """Convert Windows codepage number to Python encoding name."""
    codepage_map = {
        1250: 'cp1250',   # Central European
        1251: 'cp1251',   # Cyrillic
        1252: 'cp1252',   # Western European
        1253: 'cp1253',   # Greek
        1254: 'cp1254',   # Turkish
        1255: 'cp1255',   # Hebrew
        1256: 'cp1256',   # Arabic
        1257: 'cp1257',   # Baltic
        1258: 'cp1258',   # Vietnamese
        28592: 'iso-8859-2',  # Latin-2
        28591: 'iso-8859-1',  # Latin-1
        65001: 'utf-8',
        20127: 'ascii',
    }
    return codepage_map.get(codepage)

# Global variable to store detected codepage for current file
_current_codepage_encoding = None

def read_string_stream(ole, stream_name):
    """Read a string from a stream."""
    global _current_codepage_encoding
    
    if ole.exists(stream_name):
        try:
            data = ole.openstream(stream_name).read()
            if not data:
                return ""
            
            # Check for UTF-16 BOM or if stream name ends with 001F (Unicode)
            if stream_name.endswith('001F'):
                try:
                    result = data.decode('utf-16-le').rstrip('\x00')
                    if result:
                        return result
                except:
                    pass
            
            # For ASCII streams (001E) or fallback
            # Build encoding list with detected codepage first
            encodings = []
            if _current_codepage_encoding:
                encodings.append(_current_codepage_encoding)
            
            # Add common encodings for Central/Eastern European
            encodings.extend([
                'cp1250',      # Central European (Polish, Czech, etc.)
                'iso-8859-2',  # Latin-2 (Central European)
                'cp1252',      # Western European
                'iso-8859-1',  # Latin-1 (Western European)
                'utf-8',
            ])
            
            # Remove duplicates while preserving order
            seen = set()
            unique_encodings = []
            for e in encodings:
                if e and e not in seen:
                    seen.add(e)
                    unique_encodings.append(e)
            
            for encoding in unique_encodings:
                try:
                    decoded = data.decode(encoding)
                    # Check if decoding produced reasonable text (no replacement chars)
                    if '\ufffd' not in decoded:
                        return decoded.rstrip('\x00')
                except (UnicodeDecodeError, LookupError):
                    continue
            
            # Last resort: try cp1250 with error replacement (common for Polish)
            try:
                return data.decode('cp1250', errors='replace').rstrip('\x00')
            except:
                return data.decode('utf-8', errors='replace').rstrip('\x00')
        except:
            pass
    return ""

def read_binary_stream(ole, stream_name):
    """Read binary data from a stream."""
    if ole.exists(stream_name):
        try:
            return ole.openstream(stream_name).read()
        except:
            pass
    return None

def filetime_to_datetime(filetime):
    """Convert Windows FILETIME to datetime."""
    if filetime == 0:
        return None
    # FILETIME is 100-nanosecond intervals since 1601-01-01
    EPOCH_DIFF = 116444736000000000
    timestamp = (filetime - EPOCH_DIFF) / 10000000
    try:
        return datetime.fromtimestamp(timestamp, tz=timezone.utc)
    except:
        return None

def is_exchange_dn(email):
    """Check if an email address is an Exchange DN (not a real SMTP address)."""
    if not email:
        return False
    return email.startswith('/O=') or email.startswith('/o=') or '/CN=' in email or '/cn=' in email

def get_smtp_address(ole, prefix=""):
    """Get the SMTP email address, trying multiple properties."""
    # Try SMTP address properties first (these contain actual email addresses)
    # 0x5D01 - PidTagSenderSmtpAddress
    # 0x39FE - PidTagSmtpAddress  
    # 0x0C1F - PidTagSenderEmailAddress (may contain Exchange DN)
    
    smtp_props = ["5D01", "39FE", "0C1F"]
    
    for prop in smtp_props:
        email = read_string_stream(ole, f"{prefix}__substg1.0_{prop}001F") or \
                read_string_stream(ole, f"{prefix}__substg1.0_{prop}001E")
        if email and not is_exchange_dn(email):
            return email
    
    # If all else fails, return whatever we got from 0C1F
    return read_string_stream(ole, f"{prefix}__substg1.0_0C1F001F") or \
           read_string_stream(ole, f"{prefix}__substg1.0_0C1F001E")

def get_recipient_smtp(ole, recip_prefix):
    """Get SMTP email address for a recipient, trying multiple properties."""
    # Properties to try for SMTP address (in order of preference)
    # 0x39FE - PidTagSmtpAddress (best - actual SMTP)
    # 0x3003 - PidTagEmailAddress (may be SMTP or Exchange DN)
    # 0x5D01 - Another SMTP property
    # 0x0C1F - PR_SENDER_EMAIL_ADDRESS equivalent for recipient
    
    smtp_props = ["39FE", "3003", "5D01", "0C1F"]
    
    for prop in smtp_props:
        email = read_string_stream(ole, f"{recip_prefix}__substg1.0_{prop}001F") or \
                read_string_stream(ole, f"{recip_prefix}__substg1.0_{prop}001E")
        if email and not is_exchange_dn(email) and '@' in email:
            return email
    
    # Last resort - check if display name contains an email
    display_name = read_string_stream(ole, f"{recip_prefix}__substg1.0_3001001F") or \
                   read_string_stream(ole, f"{recip_prefix}__substg1.0_3001001E")
    if display_name and '@' in display_name:
        # Extract email from display name if it's in format "Name <email>" or just "email"
        if '<' in display_name and '>' in display_name:
            start = display_name.find('<') + 1
            end = display_name.find('>')
            return display_name[start:end]
        elif '@' in display_name and ' ' not in display_name.strip():
            return display_name.strip()
    
    return None

def parse_recipients(ole):
    """Parse recipient entries to get proper email addresses."""
    recipients_to = []
    recipients_cc = []
    recipients_bcc = []
    
    recipient_idx = 0
    while True:
        recip_prefix = f"__recip_version1.0_#{recipient_idx:08X}/"
        
        # Check if recipient exists
        recip_props = f"{recip_prefix}__properties_version1.0"
        if not ole.exists(recip_props):
            break
        
        # Get display name (0x3001)
        display_name = read_string_stream(ole, f"{recip_prefix}__substg1.0_3001001F") or \
                       read_string_stream(ole, f"{recip_prefix}__substg1.0_3001001E")
        
        # Get SMTP address using comprehensive search
        smtp_email = get_recipient_smtp(ole, recip_prefix)
        
        # Get recipient type (0x0C15): 1=To, 2=CC, 3=BCC
        recip_type = 1  # Default to To
        try:
            props_data = ole.openstream(recip_props).read()
            if len(props_data) >= 8:
                # Parse properties to find recipient type
                offset = 8
                while offset + 16 <= len(props_data):
                    prop_tag = struct.unpack('<H', props_data[offset:offset+2])[0]
                    prop_type = struct.unpack('<H', props_data[offset+2:offset+4])[0]
                    if prop_tag == 0x0C15 and prop_type == 0x0003:  # PT_LONG
                        recip_type = struct.unpack('<I', props_data[offset+8:offset+12])[0]
                        break
                    offset += 16
        except:
            pass
        
        # Format recipient - clean up display name if it contains email
        clean_display_name = display_name
        if display_name and '<' in display_name:
            clean_display_name = display_name[:display_name.find('<')].strip()
        
        if smtp_email and clean_display_name and smtp_email.lower() != clean_display_name.lower():
            recipient = f"{clean_display_name} <{smtp_email}>"
        elif smtp_email:
            recipient = smtp_email
        elif display_name:
            recipient = display_name
        else:
            recipient = None
        
        if recipient:
            if recip_type == 1:
                recipients_to.append(recipient)
            elif recip_type == 2:
                recipients_cc.append(recipient)
            elif recip_type == 3:
                recipients_bcc.append(recipient)
        
        recipient_idx += 1
    
    return {
        "to": "; ".join(recipients_to),
        "cc": "; ".join(recipients_cc),
        "bcc": "; ".join(recipients_bcc)
    }

def get_mime_type_for_extension(filename):
    """Get MIME type based on file extension."""
    ext = os.path.splitext(filename.lower())[1]
    mime_map = {
        '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
        '.png': 'image/png', '.gif': 'image/gif',
        '.bmp': 'image/bmp', '.webp': 'image/webp',
        '.tiff': 'image/tiff', '.tif': 'image/tiff',
        '.svg': 'image/svg+xml', '.ico': 'image/x-icon',
        '.pdf': 'application/pdf',
        '.doc': 'application/msword',
        '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        '.xls': 'application/vnd.ms-excel',
        '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        '.zip': 'application/zip',
        '.txt': 'text/plain',
        '.html': 'text/html', '.htm': 'text/html',
    }
    return mime_map.get(ext, 'application/octet-stream')

def clean_text_links(text):
    """Clean up text that has redundant link formats like 'text <url>'."""
    # Pattern to match: text <url> where text and url are similar
    # e.g., "http://example.com <http://example.com/>"
    pattern = r'(\S+)\s+<\1/?>'
    text = re.sub(pattern, r'\1', text)
    
    # Also clean up: "displayed text <http://...>" pattern where it's just showing the URL twice
    pattern2 = r'(https?://[^\s<>]+)\s+<\1/?>'
    text = re.sub(pattern2, r'\1', text)
    
    return text

def parse_msg(file_path):
    """Parse an MSG file."""
    global _current_codepage_encoding
    
    if not HAS_OLEFILE:
        return {"error": "olefile library not installed. Install with: pip3 install olefile"}
    
    try:
        ole = olefile.OleFileIO(file_path)
    except Exception as e:
        return {"error": f"Failed to open MSG file: {str(e)}"}
    
    try:
        # Detect codepage from MSG properties first
        codepage = get_codepage(ole)
        _current_codepage_encoding = codepage_to_encoding(codepage) if codepage else None
        
        # Read main properties
        subject = read_string_stream(ole, "__substg1.0_0037001F") or read_string_stream(ole, "__substg1.0_0037001E")
        body = read_string_stream(ole, "__substg1.0_1000001F") or read_string_stream(ole, "__substg1.0_1000001E")
        
        # Clean up redundant link formats in body
        if body:
            body = clean_text_links(body)
        
        # Get HTML body
        html_body = ""
        html_data = read_binary_stream(ole, "__substg1.0_10130102")
        if html_data:
            # Check for charset in HTML meta tag
            detected_charset = None
            try:
                # Quick scan for charset declaration
                preview = html_data[:2000].decode('ascii', errors='ignore')
                import re
                charset_match = re.search(r'charset[="\s]+([a-zA-Z0-9_-]+)', preview, re.IGNORECASE)
                if charset_match:
                    detected_charset = charset_match.group(1).lower().replace('-', '').replace('_', '')
            except:
                pass
            
            # Map common charset names
            charset_map = {
                'utf8': 'utf-8',
                'iso88592': 'iso-8859-2',
                'iso88591': 'iso-8859-1',
                'windows1250': 'cp1250',
                'windows1252': 'cp1252',
                'cp1250': 'cp1250',
                'cp1252': 'cp1252',
            }
            
            # Build encoding list with detected charset first
            encodings = ['utf-8', 'cp1250', 'cp1252', 'iso-8859-2', 'iso-8859-1', 'utf-16-le']
            if detected_charset and detected_charset in charset_map:
                preferred = charset_map[detected_charset]
                encodings = [preferred] + [e for e in encodings if e != preferred]
            
            for encoding in encodings:
                try:
                    decoded = html_data.decode(encoding)
                    # Verify it looks like HTML and doesn't have too many replacement chars
                    if ('<html' in decoded.lower() or '<body' in decoded.lower() or '<div' in decoded.lower()) and decoded.count('\ufffd') < 5:
                        html_body = decoded
                        break
                except:
                    continue
            
            if not html_body:
                html_body = html_data.decode('utf-8', errors='replace')
        
        # Get sender info with proper SMTP address
        sender_name = read_string_stream(ole, "__substg1.0_0C1A001F") or read_string_stream(ole, "__substg1.0_0C1A001E")
        sender_email = get_smtp_address(ole)
        
        # Parse recipients from recipient entries (more reliable than display fields)
        recipients = parse_recipients(ole)
        
        # Fall back to display fields if recipient parsing found nothing
        display_to = recipients["to"] or read_string_stream(ole, "__substg1.0_0E04001F") or read_string_stream(ole, "__substg1.0_0E04001E")
        display_cc = recipients["cc"] or read_string_stream(ole, "__substg1.0_0E03001F") or read_string_stream(ole, "__substg1.0_0E03001E")
        
        # Construct from field
        if sender_email and not is_exchange_dn(sender_email) and sender_name:
            from_field = f"{sender_name} <{sender_email}>"
        elif sender_email and not is_exchange_dn(sender_email):
            from_field = sender_email
        else:
            from_field = sender_name
        
        # Parse attachments with inline image support
        attachments = []
        inline_images = {}  # content_id -> data URL
        attachment_idx = 0
        
        while True:
            attach_prefix = f"__attach_version1.0_#{attachment_idx:08X}/"
            
            # Check if attachment exists
            attach_props = f"{attach_prefix}__properties_version1.0"
            if not ole.exists(attach_props):
                break
            
            filename = read_string_stream(ole, f"{attach_prefix}__substg1.0_3707001F") or \
                       read_string_stream(ole, f"{attach_prefix}__substg1.0_3707001E") or \
                       read_string_stream(ole, f"{attach_prefix}__substg1.0_3704001F") or \
                       read_string_stream(ole, f"{attach_prefix}__substg1.0_3704001E") or \
                       f"attachment_{attachment_idx + 1}"
            
            # Get Content-ID for inline images (0x3712)
            content_id = read_string_stream(ole, f"{attach_prefix}__substg1.0_3712001F") or \
                         read_string_stream(ole, f"{attach_prefix}__substg1.0_3712001E")
            
            # Get MIME type
            mime_type = read_string_stream(ole, f"{attach_prefix}__substg1.0_370E001F") or \
                        read_string_stream(ole, f"{attach_prefix}__substg1.0_370E001E")
            
            if not mime_type or mime_type == "application/octet-stream":
                mime_type = get_mime_type_for_extension(filename)
            
            # Get attachment data
            data = read_binary_stream(ole, f"{attach_prefix}__substg1.0_37010102")
            
            if data:
                b64_data = base64.b64encode(data).decode('ascii')
                
                # Check if this is an inline image
                is_inline = False
                if content_id:
                    # Store for HTML replacement
                    clean_cid = content_id.strip('<>')
                    data_url = f"data:{mime_type};base64,{b64_data}"
                    inline_images[clean_cid] = data_url
                    inline_images[content_id] = data_url  # Also store with original format
                    is_inline = True
                
                # Check attachment flags/method to determine if inline
                # 0x3713 = PR_ATTACH_CONTENT_LOCATION
                content_location = read_string_stream(ole, f"{attach_prefix}__substg1.0_3713001F") or \
                                   read_string_stream(ole, f"{attach_prefix}__substg1.0_3713001E")
                if content_location:
                    inline_images[content_location] = f"data:{mime_type};base64,{b64_data}"
                    is_inline = True
                
                attachments.append({
                    "filename": filename,
                    "mimeType": mime_type,
                    "size": len(data),
                    "data": b64_data,
                    "contentId": content_id,
                    "isInline": is_inline
                })
            
            attachment_idx += 1
        
        # Replace cid: references in HTML with data URLs
        if html_body and inline_images:
            for cid, data_url in inline_images.items():
                # Replace various CID reference formats
                html_body = html_body.replace(f'cid:{cid}', data_url)
                html_body = html_body.replace(f'CID:{cid}', data_url)
                html_body = re.sub(rf'src=["\']cid:{re.escape(cid)}["\']', f'src="{data_url}"', html_body, flags=re.IGNORECASE)
        
        # Clean up HTML links if they have the same redundant pattern
        if html_body:
            # Fix patterns like: <a href="url">url</a> <url> -> just the link
            html_body = re.sub(r'(<a[^>]*href=["\'][^"\']+["\'][^>]*>[^<]+</a>)\s*<[^>]+>', r'\1', html_body)
        
        # Construct a raw-like message for viewing
        raw_lines = []
        raw_lines.append(f"From: {from_field}")
        raw_lines.append(f"To: {display_to}")
        if display_cc:
            raw_lines.append(f"Cc: {display_cc}")
        raw_lines.append(f"Subject: {subject}")
        raw_lines.append("")  # Blank line separating headers from body
        raw_lines.append(body)
        raw_message = "\n".join(raw_lines)
        
        result = {
            "from": from_field,
            "to": display_to,
            "cc": display_cc,
            "subject": subject,
            "date": "",
            "dateISO": None,
            "body": body,
            "htmlBody": html_body,
            "rawMessage": raw_message,
            "attachments": attachments
        }
        
        return result
        
    finally:
        ole.close()

def main():
    # Ensure stdout uses UTF-8 encoding
    import io
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')
    
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No file path provided"}))
        sys.exit(1)
    
    file_path = sys.argv[1]
    
    if not os.path.exists(file_path):
        print(json.dumps({"error": f"File not found: {file_path}"}))
        sys.exit(1)
    
    result = parse_msg(file_path)
    # Use ensure_ascii=True to output \uXXXX escapes - avoids encoding issues
    print(json.dumps(result, ensure_ascii=True))
    
    if "error" in result:
        sys.exit(1)

if __name__ == "__main__":
    main()

