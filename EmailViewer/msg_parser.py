#!/usr/bin/env python3
"""
MSG (Outlook) file parser.
Uses olefile to parse the OLE compound document structure.
"""

import sys
import json
import os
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

def read_string_stream(ole, stream_name):
    """Read a string from a stream."""
    if ole.exists(stream_name):
        try:
            data = ole.openstream(stream_name).read()
            # Try UTF-16 first, then UTF-8
            try:
                return data.decode('utf-16-le').rstrip('\x00')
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

def parse_msg(file_path):
    """Parse an MSG file."""
    if not HAS_OLEFILE:
        return {"error": "olefile library not installed. Install with: pip3 install olefile"}
    
    try:
        ole = olefile.OleFileIO(file_path)
    except Exception as e:
        return {"error": f"Failed to open MSG file: {str(e)}"}
    
    try:
        # Read main properties
        subject = read_string_stream(ole, "__substg1.0_0037001F") or read_string_stream(ole, "__substg1.0_0037001E")
        body = read_string_stream(ole, "__substg1.0_1000001F") or read_string_stream(ole, "__substg1.0_1000001E")
        html_body = ""
        html_data = read_binary_stream(ole, "__substg1.0_10130102")
        if html_data:
            try:
                html_body = html_data.decode('utf-8', errors='replace')
            except:
                html_body = html_data.decode('latin-1', errors='replace')
        
        sender_name = read_string_stream(ole, "__substg1.0_0C1A001F") or read_string_stream(ole, "__substg1.0_0C1A001E")
        sender_email = read_string_stream(ole, "__substg1.0_0C1F001F") or read_string_stream(ole, "__substg1.0_0C1F001E")
        display_to = read_string_stream(ole, "__substg1.0_0E04001F") or read_string_stream(ole, "__substg1.0_0E04001E")
        display_cc = read_string_stream(ole, "__substg1.0_0E03001F") or read_string_stream(ole, "__substg1.0_0E03001E")
        
        # Construct from field
        if sender_email and sender_name:
            from_field = f"{sender_name} <{sender_email}>"
        elif sender_email:
            from_field = sender_email
        else:
            from_field = sender_name
        
        # Parse attachments
        attachments = []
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
            
            mime_type = read_string_stream(ole, f"{attach_prefix}__substg1.0_370E001F") or \
                        read_string_stream(ole, f"{attach_prefix}__substg1.0_370E001E") or \
                        "application/octet-stream"
            
            data = read_binary_stream(ole, f"{attach_prefix}__substg1.0_37010102")
            
            if data:
                attachments.append({
                    "filename": filename,
                    "mimeType": mime_type,
                    "size": len(data),
                    "data": base64.b64encode(data).decode('ascii')
                })
            
            attachment_idx += 1
        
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
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No file path provided"}))
        sys.exit(1)
    
    file_path = sys.argv[1]
    
    if not os.path.exists(file_path):
        print(json.dumps({"error": f"File not found: {file_path}"}))
        sys.exit(1)
    
    result = parse_msg(file_path)
    print(json.dumps(result, ensure_ascii=False))
    
    if "error" in result:
        sys.exit(1)

if __name__ == "__main__":
    main()

