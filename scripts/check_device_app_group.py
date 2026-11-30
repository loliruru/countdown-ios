"""Check App Group configuration, signatures and profiles in a re-signed Countdown IPA."""

import argparse
import base64
import plistlib
import re
import struct
import subprocess
import sys
from datetime import datetime, timezone
from zipfile import BadZipFile, ZipFile


GROUP_ENTITLEMENT = "com.apple.security.application-groups"
TEAM_ENTITLEMENT = "com.apple.developer.team-identifier"
APP_PATH = "Payload/Countdown.app"
WIDGET_PATH = f"{APP_PATH}/PlugIns/CountdownWidgets.appex"


def read_profile(data):
    if sys.platform == "win32":
        script = """
            $ErrorActionPreference = 'Stop'
            Add-Type -AssemblyName System.Security
            $inputBytes = [IO.MemoryStream]::new()
            [Console]::OpenStandardInput().CopyTo($inputBytes)
            $cms = [Security.Cryptography.Pkcs.SignedCms]::new()
            $cms.Decode($inputBytes.ToArray())
            $cms.CheckSignature($true)
            $content = $cms.ContentInfo.Content
            [Console]::OpenStandardOutput().Write($content, 0, $content.Length)
        """
        encoded = base64.b64encode(script.encode("utf-16le")).decode("ascii")
        command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-EncodedCommand", encoded]
    elif sys.platform == "darwin":
        command = ["security", "cms", "-D"]
    else:
        command = ["openssl", "cms", "-verify", "-inform", "DER", "-noverify"]
    result = subprocess.run(command, input=data, capture_output=True, check=True)
    return plistlib.loads(result.stdout)


def signature_slots(binary):
    """Read the entitlement slots of the thin arm64 device executable."""
    magic, cpu, _, file_type, count = struct.unpack_from("<5I", binary)
    if (magic, cpu, file_type) != (0xFEEDFACF, 0x0100000C, 2):
        raise ValueError("不是本项目的 arm64 设备可执行文件")

    offset = 32
    for _ in range(count):
        command, size = struct.unpack_from("<II", binary, offset)
        if size < 8 or offset + size > len(binary):
            raise ValueError("Mach-O 加载命令无效")
        if command == 0x1D:
            if size < 16:
                raise ValueError("Mach-O 签名命令无效")
            start, length = struct.unpack_from("<II", binary, offset + 8)
            if start + length > len(binary):
                raise ValueError("Mach-O 签名数据不完整")
            break
        offset += size
    else:
        return {}

    signature = memoryview(binary)[start:start + length]
    magic, length, count = struct.unpack_from(">3I", signature)
    header_end = 12 + 8 * count
    if magic != 0xFADE0CC0 or not header_end <= length <= len(signature):
        raise ValueError("Mach-O 签名结构无效")

    slots = {}
    for number in range(count):
        slot, start = struct.unpack_from(">II", signature, 12 + 8 * number)
        if not header_end <= start <= length - 8:
            raise ValueError("Mach-O 签名区段无效")
        _, size = struct.unpack_from(">II", signature, start)
        if size < 8 or start + size > length:
            raise ValueError("Mach-O 签名区段无效")
        slots[slot] = bytes(signature[start + 8:start + size])
    return slots


def declares_group(entitlements, group):
    groups = entitlements.get(GROUP_ENTITLEMENT)
    return isinstance(groups, list) and group in groups


def check_bundle(package, path):
    info = plistlib.loads(package.read(f"{path}/Info.plist"))
    group = info.get("CountdownAppGroup")
    bundle_id = info["CFBundleIdentifier"]
    issues = []
    if not isinstance(group, str) or not re.fullmatch(r"group\.[A-Za-z0-9.-]+", group):
        issues.append("Info.plist 缺少有效的 CountdownAppGroup")
        group = None

    slots = signature_slots(package.read(f"{path}/{info['CFBundleExecutable']}"))
    if not slots.get(0x10000):
        issues.append("缺少开发者证书签名")
    claims = plistlib.loads(slots[5]) if slots.get(5) else {}
    if group and not declares_group(claims, group):
        issues.append(f"最终签名未声明 {group}")
    if not slots.get(7):
        issues.append("最终签名缺少 DER entitlements")

    try:
        profile = read_profile(package.read(f"{path}/embedded.mobileprovision"))
    except KeyError:
        issues.append("缺少 embedded.mobileprovision")
    except (OSError, subprocess.CalledProcessError, plistlib.InvalidFileException):
        issues.append("无法解析 embedded.mobileprovision")
    else:
        allowed = profile.get("Entitlements", {})
        if group and not declares_group(allowed, group):
            issues.append(f"描述文件未授权 {group}")
        profile_id = allowed.get("application-identifier", "")
        if not profile_id.endswith(f".{bundle_id}") or claims.get("application-identifier") != profile_id:
            issues.append("描述文件、最终签名和 Bundle ID 未对应同一个 App ID")
        if not claims.get(TEAM_ENTITLEMENT) or claims.get(TEAM_ENTITLEMENT) != allowed.get(TEAM_ENTITLEMENT):
            issues.append("描述文件与最终签名的 Team 不一致")
        expires = profile.get("ExpirationDate")
        if not isinstance(expires, datetime) or expires.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc):
            issues.append("描述文件已过期或缺少有效期")

    return bundle_id, group, claims.get(TEAM_ENTITLEMENT), issues


def check_ipa(path):
    issues = []
    with ZipFile(path) as package:
        app_id, app_group, app_team, app_issues = check_bundle(package, APP_PATH)
        widget_id, widget_group, widget_team, widget_issues = check_bundle(package, WIDGET_PATH)
    issues.extend(f"主 App ({app_id})：{issue}" for issue in app_issues)
    issues.extend(f"小组件 ({widget_id})：{issue}" for issue in widget_issues)
    if not widget_id.startswith(f"{app_id}."):
        issues.append("小组件 Bundle ID 必须以主 App 的 Bundle ID 开头")
    if app_group != widget_group:
        issues.append(f"两个目标配置了不同的 App Group（{app_group}、{widget_group}）")
    if app_team and widget_team and app_team != widget_team:
        issues.append("主 App 与小组件的签名 Team 不一致")
    return app_group, issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", help="签名方最终用于安装的 IPA")
    args = parser.parse_args()
    try:
        group, issues = check_ipa(args.ipa)
    except (OSError, BadZipFile, KeyError, ValueError, struct.error, plistlib.InvalidFileException) as error:
        print(f"无法检查设备 IPA。{error}", file=sys.stderr)
        return 1
    if issues:
        for issue in issues:
            print(issue, file=sys.stderr)
        return 1
    print(f"主 App 与小组件的签名和描述文件均声明同一个 App Group：{group}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
