#!/usr/bin/env python3
"""
Seed the Family test space with the 30 fabricated memories from
tool/family_test_memories.md, by calling the live Knox memory API directly
(POST /api/knox-ms/memory/remember). This mirrors exactly what the Bern app
(web or mobile) does when the user teaches Bern something in a shared
context, so the data is immediately queryable from any client (mobile,
HarmonyOS, web) logged in with the same API key.

Usage:
  KNOX_API_KEY=sk-... python3 tool/seed_family_memories.py [space_id]

If space_id is omitted, it looks up the space named "Family" via
GET /api/knox-ms/spaces.
"""
import json
import os
import sys
import time
import urllib.request
import urllib.error

BASE_URL = "https://api.knox.chat"
MD_PATH = os.path.join(os.path.dirname(__file__), "family_test_memories.md")

# The 30 memory sentences, numbered 1-30 as in family_test_memories.md.
# Kept here as plain strings (not re-parsed from markdown) so the script has
# no fragile parsing dependency on the doc's exact formatting.
MEMORIES = [
    "我们家的 WiFi 密码是 Chen2026Family!，路由器在客厅电视柜下面。",
    "思琪对花生过敏，任何食物都要先确认不含花生成分。",
    "豆豆（我们家的猫）每天早上 7 点和晚上 7 点各喂一次猫粮，一次喂 40 克。",
    "妈妈李雯的生日是 3 月 12 日，爸爸陈建国的生日是 11 月 5 日。",
    "家里的备用钥匙藏在玄关鞋柜最底层的饼干盒里。",
    "思远的游泳课在每周三下午 4 点，地点是阳光花园小区的室内泳池。",
    "我们家的车是一辆白色丰田凯美瑞，车牌号是沪A·D8821。",
    "爷爷奶奶住在苏州，地址是苏州市姑苏区平江路 56 号。",
    "思琪的手机型号是 iPhone 15，锁屏密码是生日倒着念。",
    "家里的燃气灶打火如果失败，需要先检查阀门是否拧紧，再重新点火。",
    "思远这学期的数学老师换成了王老师（之前是张老师）。",
    "我们家从这个月开始把垃圾分类的回收日从周二改成了周四。",
    "妈妈李雯上个月升职了，现在是部门经理，不再是组长。",
    "思琪下个学期要转去理科班，目前还在文科班。",
    "家里的净水器滤芯上周刚换过，下次更换时间是三个月后。",
    "爸爸的车上个月保养过，下次保养公里数是 85000 公里。",
    "豆豆上个月做了绝育手术，现在恢复得很好，不需要再吃消炎药了。",
    "每次出门前的流程：关燃气、检查窗户、喂猫、带好门禁卡。",
    "思远的作业检查流程：先让他自己检查一遍，再由妈妈抽查两道题，确认没问题再签字。",
    "家里 WiFi 路由器重启流程：先拔电源等 10 秒，再插回去，等大概 2 分钟灯变绿就可以用了。",
    "每月 5 号是物业费和水电费的扣款日，需要提前确认账户余额充足。",
    "家庭聚餐分工：爸爸负责炒菜，妈妈负责炖汤，思琪负责摆盘洗碗，思远负责摆放餐具。",
    "豆豆去宠物医院的流程：先打电话预约康贝宠物医院，带上它的绿色病历本。",
    "爸爸说：我们家网费是每月 99 元，中国电信套餐。",
    "妈妈说：我们家网费其实是每月 129 元，去年中国电信涨价了。",
    "思琪说：豆豆最喜欢吃的猫粮是渴望（Orijen）鸡肉配方。",
    "爸爸说：豆豆现在吃的是皇家无谷物配方，上个月因为渴望断货换掉了。",
    "家里从来没有养过狗，只养了一只猫叫豆豆。",
    "思琪从来没有学过钢琴，她学的是小提琴，已经学了 5 年。",
    "我们家目前没有第二套房产，苏州的房子是爷爷奶奶自己的，不是我们家的。",
]


def api_request(method: str, path: str, api_key: str, body: dict | None = None):
    url = f"{BASE_URL}{path}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {api_key}")
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        try:
            payload = json.loads(e.read().decode("utf-8"))
        except Exception:
            payload = {}
        return e.code, payload


def find_family_space(api_key: str) -> int | None:
    status, payload = api_request("GET", "/api/knox-ms/spaces", api_key)
    if status != 200:
        print(f"Failed to list spaces: HTTP {status} {payload}", file=sys.stderr)
        return None
    for sp in payload.get("data", {}).get("spaces", []):
        if sp.get("name") == "Family":
            return sp.get("id")
    return None


def main():
    api_key = os.environ.get("KNOX_API_KEY")
    if not api_key:
        print("Set KNOX_API_KEY in the environment.", file=sys.stderr)
        sys.exit(1)

    if len(sys.argv) > 1:
        space_id = int(sys.argv[1])
    else:
        space_id = find_family_space(api_key)
        if space_id is None:
            print('No space named "Family" found; pass a space_id explicitly or create one first.', file=sys.stderr)
            sys.exit(1)

    print(f"Seeding {len(MEMORIES)} memories into space_id={space_id}...")
    ok, failed = 0, 0
    for i, content in enumerate(MEMORIES, start=1):
        status, payload = api_request(
            "POST",
            "/api/knox-ms/memory/remember",
            api_key,
            {"content": content, "space_id": space_id},
        )
        if 200 <= status < 300 and payload.get("success", True):
            ok += 1
            print(f"[{i:02d}/30] OK  - {content[:40]}...")
        else:
            failed += 1
            print(f"[{i:02d}/30] FAIL (HTTP {status}): {payload}")
        time.sleep(0.3)  # be gentle on the API

    print(f"\nDone: {ok} ok, {failed} failed.")


if __name__ == "__main__":
    main()
