#!/usr/bin/env python3
"""Synthetic phone screenshots for the seniors walkthrough seed (made by us, no personal data).

Each screen is an everyday phone screen an older person might keep: a weather card, a recipe, a map with no real
address, a calendar month, a boarding-pass mock with made-up data, a shopping list, a bus timetable, a step chart,
a parking reminder, a garden note. No people, faces, names, phone numbers, emails, logos or brands. Places are
made-up town names. Size is the iPhone 17 Pro screen, 1206 x 2622, with an iOS-style status bar at 9:41.

    make-screens.py <out-dir> <count>      writes screen-00.png ...
    make-screens.py --papers <out-dir> <n>  photos of receipts and printed pages on a table (paper-NN.jpg)
    make-screens.py --slides <out-dir> <n>  photos of a chart on a monitor (slide-NN.jpg)
    make-screens.py --probe <out-dir>      writes the few files the probe workflow tests
"""
from __future__ import annotations

import os
import random
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1206, 2622
FONTS = [os.environ.get("SCREEN_FONT", ""), "/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc",
         "/System/Library/Fonts/Supplemental/Arial.ttf", "/Library/Fonts/Arial.ttf"]
TOWNS = ["Lakeside", "Hillview", "Brookfield", "Elm Harbor", "Westmoor", "Fairhaven", "Stonebridge", "Maple Falls"]
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    for path in FONTS:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size, index=1 if bold and path.endswith(".ttc") else 0)
            except OSError:
                continue
    return ImageFont.load_default(size)


def canvas(bg: str, dark_text: bool = True) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(img)
    ink = "#111111" if dark_text else "#ffffff"
    d.text((120, 52), "9:41", font=font(52, True), fill=ink)
    for i, h in enumerate([16, 22, 28, 34]):  # signal bars
        d.rounded_rectangle((900 + i * 22, 96 - h, 914 + i * 22, 96), 3, fill=ink)
    d.rounded_rectangle((1010, 62, 1086, 98), 10, outline=ink, width=4)
    d.rounded_rectangle((1016, 68, 1066, 92), 6, fill=ink)
    d.rounded_rectangle((W // 2 - 140, H - 40, W // 2 + 140, H - 30), 5, fill=ink)  # home indicator
    return img, d


def card(d: ImageDraw.ImageDraw, box, fill="#ffffff", r=44):
    d.rounded_rectangle(box, r, fill=fill)


def weather(rng: random.Random) -> Image.Image:
    top, panel = rng.choice([("#4a7fb5", "#6f99c6"), ("#5b8fc7", "#7ea7d4"), ("#3c6e9e", "#628bb3"), ("#6a93b8", "#8badca")])
    img, d = canvas(top, dark_text=False)
    town = rng.choice(TOWNS)
    t = rng.randint(4, 27)
    d.text((W // 2, 300), town, font=font(76, True), fill="white", anchor="mm")
    d.text((W // 2, 520), f"{t}°", font=font(260), fill="white", anchor="mm")
    d.text((W // 2, 720), rng.choice(["Mostly sunny", "Light rain", "Cloudy", "Clear", "Showers later"]),
           font=font(58), fill="white", anchor="mm")
    card(d, (60, 860, W - 60, 1460), fill=panel)
    first = rng.randint(0, 6)
    for i in range(7):
        y = 930 + i * 76
        d.text((120, y), "Today" if i == 0 else DAYS[(first + i) % 7], font=font(50, True), fill="white")
        lo, hi = t - rng.randint(2, 8), t + rng.randint(0, 6)
        d.text((W - 120, y), f"{lo}°   {hi}°", font=font(50), fill="white", anchor="ra")
    card(d, (60, 1520, W - 60, 1900), fill=panel)
    d.text((120, 1580), "Hourly", font=font(48, True), fill="white")
    for i in range(6):
        x = 150 + i * 170
        d.text((x, 1700), f"{(9 + i * 2) % 24:02d}", font=font(44), fill="white", anchor="mm")
        d.ellipse((x - 30, 1760, x + 30, 1820), fill="#ffd45e")
        d.text((x, 1860), f"{t + rng.randint(-2, 3)}°", font=font(44), fill="white", anchor="mm")
    return img


def recipe(rng: random.Random) -> Image.Image:
    img, d = canvas("#fffaf3")
    name, items = rng.choice([
        ("Apple crumble", ["4 apples", "100 g oats", "80 g butter", "60 g brown sugar", "1 tsp cinnamon"]),
        ("Vegetable soup", ["2 carrots", "1 onion", "2 potatoes", "1 litre stock", "Fresh parsley"]),
        ("Banana bread", ["3 ripe bananas", "250 g flour", "2 eggs", "100 g sugar", "1 tsp baking soda"]),
        ("Lemon drizzle cake", ["2 lemons", "225 g flour", "225 g butter", "4 eggs", "Icing sugar"]),
        ("Tomato pasta", ["400 g pasta", "1 tin tomatoes", "2 cloves garlic", "Olive oil", "Basil"]),
    ])
    d.rectangle((0, 140, W, 900), fill=rng.choice(["#e9b48a", "#d9c27a", "#b9cf9a", "#e7a17a"]))
    for _ in range(9):
        x, y, r = rng.randint(80, W - 80), rng.randint(220, 820), rng.randint(40, 110)
        d.ellipse((x - r, y - r, x + r, y + r), fill=rng.choice(["#f4d2a8", "#c97b4a", "#fbe6c8", "#a35b33"]))
    d.text((80, 960), name, font=font(84, True), fill="#2b1d12")
    d.text((80, 1080), f"Serves {rng.randint(2, 6)}  ·  {rng.choice([25, 35, 45, 60])} min", font=font(46), fill="#7a6656")
    d.text((80, 1200), "Ingredients", font=font(56, True), fill="#2b1d12")
    for i, it in enumerate(items):
        d.ellipse((90, 1305 + i * 90, 114, 1329 + i * 90), fill="#c8501f")
        d.text((150, 1290 + i * 90), it, font=font(50), fill="#2b1d12")
    d.text((80, 1790), "Method", font=font(56, True), fill="#2b1d12")
    for i, step in enumerate(["Heat the oven.", "Mix everything gently.", "Bake until golden.", "Leave to cool."]):
        d.text((80, 1890 + i * 84), f"{i + 1}. {step}", font=font(48), fill="#3d2d20")
    return img


def map_screen(rng: random.Random) -> Image.Image:
    img, d = canvas("#eef0e6")
    for _ in range(5):  # parks and water
        x, y = rng.randint(0, W - 300), rng.randint(200, H - 900)
        d.rounded_rectangle((x, y, x + rng.randint(200, 420), y + rng.randint(160, 380)), 40,
                            fill=rng.choice(["#cfe6bf", "#bcd9f0"]))
    for i in range(9):
        y = 260 + i * 230 + rng.randint(-40, 40)
        d.line((0, y, W, y + rng.randint(-80, 80)), fill="white", width=rng.choice([22, 30, 44]))
    for i in range(6):
        x = 120 + i * 200 + rng.randint(-40, 40)
        d.line((x, 140, x + rng.randint(-120, 120), H - 600), fill="white", width=rng.choice([22, 30]))
    d.line((260, 1800, 480, 1400, 760, 1250, 900, 820), fill="#2f7dd1", width=22, joint="curve")
    d.ellipse((230, 1770, 290, 1830), fill="#2f7dd1", outline="white", width=8)
    d.ellipse((860, 760, 940, 840), fill="#c8501f", outline="white", width=8)
    card(d, (40, H - 620, W - 40, H - 80), fill="#ffffff")
    place = rng.choice(["Garden centre", "Library", "Riverside car park", "Farmers market", "Community hall"])
    d.text((100, H - 560), place, font=font(64, True), fill="#111")
    d.text((100, H - 470), f"{rng.choice(TOWNS)}  ·  {rng.randint(4, 25)} min walk", font=font(46), fill="#666")
    card(d, (100, H - 360, W - 100, H - 230), fill="#2f7dd1", r=40)
    d.text((W // 2, H - 295), "Directions", font=font(52, True), fill="white", anchor="mm")
    return img


def calendar(rng: random.Random) -> Image.Image:
    img, d = canvas("#ffffff")
    month = rng.choice(["March", "April", "May", "June", "September", "October", "November"])
    d.text((80, 200), month, font=font(96, True), fill="#c8501f")
    for i, day in enumerate("MTWTFSS"):
        d.text((120 + i * 150, 380), day, font=font(42), fill="#888", anchor="mm")
    start = rng.randint(0, 6)
    marks = set(rng.sample(range(1, 29), 6))
    for n in range(1, 31):
        k = start + n - 1
        x, y = 120 + (k % 7) * 150, 500 + (k // 7) * 150
        if n in marks:
            d.ellipse((x - 52, y - 52, x + 52, y + 52), fill="#ffe7d3")
        d.text((x, y), str(n), font=font(52), fill="#111", anchor="mm")
    events = rng.sample(["Dentist 10:00", "Book club 14:30", "Bins out", "Garden club 11:00", "Eye test 09:15",
                         "Library returns", "Choir practice 19:00", "Flu jab 10:40", "Bake sale"], 4)
    for i, e in enumerate(events):
        y = 1560 + i * 190
        card(d, (60, y, W - 60, y + 160), fill="#f6f1ec", r=30)
        d.rectangle((60, y + 20, 72, y + 140), fill="#c8501f")
        d.text((110, y + 50), e, font=font(52), fill="#111")
    return img


def boarding(rng: random.Random) -> Image.Image:
    img, d = canvas("#1f3a5f", dark_text=False)
    card(d, (60, 220, W - 60, H - 180), fill="#ffffff", r=50)
    a, b = rng.sample(TOWNS, 2)
    d.text((120, 300), "BOARDING PASS", font=font(46, True), fill="#1f3a5f")
    d.text((120, 420), a[:3].upper(), font=font(150, True), fill="#111")
    d.text((W - 120, 420), b[:3].upper(), font=font(150, True), fill="#111", anchor="ra")
    d.text((120, 600), a, font=font(44), fill="#666")
    d.text((W - 120, 600), b, font=font(44), fill="#666", anchor="ra")
    fields = [("FLIGHT", f"{rng.randint(100, 899)}"), ("GATE", f"{rng.choice('ABCD')}{rng.randint(1, 30)}"),
              ("SEAT", f"{rng.randint(3, 38)}{rng.choice('ACDF')}"), ("BOARDS", f"{rng.randint(6, 20):02d}:{rng.choice(['05', '20', '35', '50'])}")]
    for i, (k, v) in enumerate(fields):
        x = 120 + (i % 2) * 520
        y = 760 + (i // 2) * 220
        d.text((x, y), k, font=font(40), fill="#888")
        d.text((x, y + 60), v, font=font(80, True), fill="#111")
    d.text((120, 1250), "PASSENGER", font=font(40), fill="#888")
    d.text((120, 1310), "SAMPLE TRAVELLER", font=font(60, True), fill="#111")
    for i in range(29):  # a made-up code pattern, not a real barcode
        for j in range(29):
            if rng.random() < 0.48 or (i < 7 and j < 7) or (i < 7 and j > 21) or (i > 21 and j < 7):
                d.rectangle((303 + i * 21, 1520 + j * 21, 323 + i * 21, 1540 + j * 21), fill="#111")
    return img


def checklist(rng: random.Random) -> Image.Image:
    img, d = canvas("#fbf7ef")
    title, items = rng.choice([
        ("Shopping", ["Milk", "Bread", "Eggs", "Tomatoes", "Tea bags", "Porridge oats", "Bird seed", "Batteries"]),
        ("To do", ["Water the roses", "Post the parcel", "Call about the boiler", "Return library books",
                   "Book a haircut", "Sort the shed", "Renew the bus pass"]),
        ("Garden plan", ["Sow sweet peas", "Prune the apple tree", "Feed the lawn", "Plant tulip bulbs",
                         "Net the strawberries", "Turn the compost"]),
        ("Packing", ["Reading glasses", "Phone charger", "Rain coat", "Walking shoes", "Tablets", "Sun hat"]),
    ])
    d.text((80, 200), title, font=font(96, True), fill="#111")
    done = set(rng.sample(range(len(items)), rng.randint(1, 3)))
    for i, it in enumerate(items):
        y = 400 + i * 150
        d.ellipse((90, y, 160, y + 70), outline="#c8501f", width=6, fill="#c8501f" if i in done else None)
        d.text((200, y + 6), it, font=font(58), fill="#999" if i in done else "#111")
        d.line((200, y + 110, W - 80, y + 110), fill="#ece4d8", width=3)
    return img


def timetable(rng: random.Random) -> Image.Image:
    img, d = canvas("#ffffff")
    route = rng.randint(2, 99)
    a, b = rng.sample(TOWNS, 2)
    d.rectangle((0, 140, W, 420), fill="#2f6f4f")
    d.text((80, 190), f"Bus {route}", font=font(96, True), fill="white")
    d.text((80, 320), f"{a} to {b}", font=font(54), fill="white")
    hour, every = rng.randint(6, 9), rng.choice([15, 20, 30])
    for i in range(12):
        y = 500 + i * 140
        m = (i * every) % 60
        h = hour + (i * every) // 60
        d.text((80, y), f"{h:02d}:{m:02d}", font=font(64, True), fill="#111")
        d.text((420, y + 8), rng.choice(["Market Square", "Station", "Hospital", "High Street", "Park Gates"]),
               font=font(52), fill="#444")
        d.line((80, y + 110, W - 80, y + 110), fill="#eee", width=3)
    return img


def steps(rng: random.Random) -> Image.Image:
    img, d = canvas("#111111", dark_text=False)
    d.text((80, 220), "Steps", font=font(96, True), fill="white")
    total = rng.randint(3200, 11800)
    d.text((80, 380), f"{total:,}", font=font(150, True), fill="#ff8a5c")
    d.text((80, 560), "daily average this week", font=font(46), fill="#aaa")
    base = 1700
    for i in range(7):
        h = rng.randint(300, 900)
        x = 110 + i * 150
        d.rounded_rectangle((x, base - h, x + 96, base), 20, fill="#ff8a5c")
        d.text((x + 48, base + 60), DAYS[i], font=font(42), fill="#aaa", anchor="mm")
    card(d, (60, 1900, W - 60, 2250), fill="#222222")
    d.text((120, 1960), "Distance", font=font(46), fill="#aaa")
    d.text((120, 2030), f"{rng.randint(2, 9)}.{rng.randint(0, 9)} km", font=font(84, True), fill="white")
    return img


def parking(rng: random.Random) -> Image.Image:
    img, d = canvas("#fff7ee")
    d.text((80, 220), "Parked here", font=font(96, True), fill="#111")
    card(d, (60, 400, W - 60, 1300), fill="#ffe7d3")
    level, row = rng.randint(1, 5), rng.choice("ABCDEFG")
    d.text((W // 2, 700), f"Level {level}", font=font(150, True), fill="#c8501f", anchor="mm")
    d.text((W // 2, 950), f"Row {row}  ·  Bay {rng.randint(1, 60)}", font=font(90), fill="#111", anchor="mm")
    d.text((80, 1420), rng.choice(["Riverside car park", "Station car park", "Market car park"]), font=font(58, True), fill="#111")
    d.text((80, 1520), f"Paid until {rng.randint(11, 17)}:{rng.choice(['00', '30'])}", font=font(54), fill="#666")
    return img


def notes(rng: random.Random) -> Image.Image:
    img, d = canvas("#fffdf5")
    title, lines = rng.choice([
        ("Plant care", ["Water once a week in winter.", "Keep out of direct sun.", "Repot in the spring.",
                        "Feed every two weeks.", "Mist the leaves in summer.", "Turn the pot now and then."]),
        ("Knitting pattern", ["Cast on 40 stitches.", "Knit 2, purl 2 for 10 rows.", "Change needles at row 30.",
                              "Decrease every 4th row.", "Cast off loosely.", "Block before sewing up."]),
        ("Tea blend", ["2 spoons of leaves.", "Water just off the boil.", "Brew for 4 minutes.",
                       "Add a slice of lemon.", "A little honey if you like.", "Good with shortbread."]),
        ("Birds seen", ["Robin by the feeder, 8 am.", "Two blue tits on the hedge.", "Blackbird singing at dusk.",
                        "A wren in the ivy.", "Goldfinches on the thistles.", "Heron over the pond."]),
    ])
    d.text((80, 200), title, font=font(84, True), fill="#111")
    for i, line in enumerate(lines):
        d.text((80, 400 + i * 120), line, font=font(56), fill="#333")
    return img


MAKERS = [weather, recipe, map_screen, calendar, boarding, checklist, timetable, steps, parking, notes]


def make(index: int) -> Image.Image:
    rng = random.Random(4200 + index)
    return MAKERS[index % len(MAKERS)](rng)


# Photos of paper and screens (camera-style 3024 x 4032 JPEGs, not screenshots): receipts and printed pages on a
# table for "Receipts & documents", and a chart on a monitor for "Photos of screens & slides". Made-up data only.
PW, PH = 3024, 4032


def table(rng: random.Random, tone) -> Image.Image:
    import numpy as np
    gen = np.random.default_rng(rng.randint(0, 9999))
    base = np.zeros((PH // 4, PW // 4, 3), np.float32) + np.array(tone, np.float32)
    rows = np.cumsum(gen.normal(0, 1, (PH // 4, 1)), axis=0)
    base += (np.sin(rows / 9.0) * (rng.random() * 6 + 8))[..., None]
    base += gen.normal(0, 4, base.shape)
    return Image.fromarray(np.clip(base, 0, 255).astype("uint8")).resize((PW, PH), Image.BICUBIC)


def place(bg: Image.Image, sheet: Image.Image, rng: random.Random, scale: float) -> Image.Image:
    from PIL import ImageFilter
    w = int(PW * scale)
    h = int(sheet.height * w / sheet.width)
    if h > PH * 0.9:
        h = int(PH * 0.9)
        w = int(sheet.width * h / sheet.height)
    sheet = sheet.resize((w, h), Image.LANCZOS).rotate(rng.uniform(-7, 7), expand=True, resample=Image.BICUBIC,
                                                          fillcolor=(0, 0, 0, 0))
    shadow = Image.new("RGBA", sheet.size, (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 110), mask=sheet.split()[3])
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    x = (PW - sheet.width) // 2 + rng.randint(-120, 120)
    y = (PH - sheet.height) // 2 + rng.randint(-160, 160)
    out = bg.convert("RGBA")
    out.alpha_composite(shadow, (max(0, x + 30), max(0, y + 40)))
    out.alpha_composite(sheet, (max(0, x), max(0, y)))
    light = Image.linear_gradient("L").resize((PW, PH)).rotate(rng.choice([0, 90, 180, 270]))
    out = Image.composite(out, Image.new("RGBA", (PW, PH), (0, 0, 0, 255)), light.point(lambda v: 200 + v // 5))
    return out.convert("RGB")


def receipt(rng: random.Random) -> Image.Image:
    w, h = 900, rng.randint(1900, 2500)
    img = Image.new("RGBA", (w, h), (250, 249, 244, 255))
    d = ImageDraw.Draw(img)
    shop = rng.choice(["GARDEN CENTRE", "HARDWARE STORE", "BAKERY", "PHARMACY", "GREENGROCER", "CAFE"])
    d.text((w // 2, 110), shop, font=font(64, True), fill="#222", anchor="mm")
    d.text((w // 2, 190), rng.choice(TOWNS), font=font(40), fill="#444", anchor="mm")
    d.text((60, 280), f"{rng.randint(1, 28):02d}/{rng.randint(1, 12):02d}   {rng.randint(8, 18):02d}:{rng.randint(0, 59):02d}",
           font=font(38), fill="#333")
    items = rng.sample(["Compost 40L", "Seed tray", "Bird seed", "Gloves", "Twine", "Tulip bulbs", "Light bulb", "Screws",
                        "Paint brush", "Loaf", "Scones x4", "Tea", "Plasters", "Tissues", "Apples", "Carrots",
                        "Flat white", "Fruit cake"], rng.randint(5, 9))
    y, total = 380, 0.0
    for it in items:
        price = rng.randint(80, 1999) / 100
        total += price
        d.text((60, y), it, font=font(42), fill="#222")
        d.text((w - 60, y), f"{price:.2f}", font=font(42), fill="#222", anchor="ra")
        y += 80
    d.line((60, y + 10, w - 60, y + 10), fill="#555", width=3)
    d.text((60, y + 50), "TOTAL", font=font(54, True), fill="#111")
    d.text((w - 60, y + 50), f"{total:.2f}", font=font(54, True), fill="#111", anchor="ra")
    d.text((60, y + 160), "CARD", font=font(40), fill="#333")
    d.text((w - 60, y + 160), f"{total:.2f}", font=font(40), fill="#333", anchor="ra")
    d.text((w // 2, y + 300), "THANK YOU", font=font(44, True), fill="#333", anchor="mm")
    for i in range(40):
        d.rectangle((120 + i * 16, y + 380, 120 + i * 16 + rng.choice([3, 6, 9]), y + 520), fill="#222")
    return img


def page(rng: random.Random) -> Image.Image:
    w, h = 2100, 2970
    img = Image.new("RGBA", (w, h), (252, 252, 250, 255))
    d = ImageDraw.Draw(img)
    title = rng.choice(["Garden club newsletter", "Boiler service record", "Library opening hours", "Allotment rules",
                        "Bus pass renewal", "Recipe: Victoria sponge", "Community hall booking", "Warranty card"])
    d.text((160, 200), title, font=font(96, True), fill="#111")
    words = ("please keep this page for your records the next visit will be arranged by letter opening times may change "
             "over the holidays bring this page with you when you come in thank you for your help this season").split()
    y = 420
    for _ in range(rng.randint(14, 22)):
        line = " ".join(rng.choice(words) for _ in range(rng.randint(8, 12)))
        d.text((160, y), line.capitalize(), font=font(52), fill="#333")
        y += 92
        if rng.random() < 0.15:
            y += 60
    d.rectangle((160, h - 420, w - 160, h - 300), outline="#999", width=4)
    return img


def slide_photo(rng: random.Random) -> Image.Image:
    bg = table(rng, rng.choice([(70, 62, 56), (52, 56, 62), (88, 80, 70)]))
    sw, sh = 2400, 1500
    s = Image.new("RGBA", (sw + 120, sh + 120), (18, 18, 20, 255))
    d = ImageDraw.Draw(s)
    face = rng.choice(["#ffffff", "#f4f1ea", "#1d2b3a"])
    d.rectangle((60, 60, 60 + sw, 60 + sh), fill=face)
    ink = "#ffffff" if face == "#1d2b3a" else "#1d1d1d"
    d.text((160, 140), rng.choice(["Quarterly plan", "Club budget", "Garden rota", "Walking group miles", "Rainfall by month"]),
           font=font(110, True), fill=ink)
    bars = [rng.randint(200, 900) for _ in range(rng.randint(5, 8))]
    base = 60 + sh - 160
    for i, b in enumerate(bars):
        x = 260 + i * (sw - 400) // len(bars)
        d.rectangle((x, base - b, x + 150, base), fill=rng.choice(["#c8501f", "#2f6f4f", "#2f7dd1", "#d9a441"]))
    d.line((220, base, 60 + sw - 140, base), fill=ink, width=6)
    s = s.rotate(rng.uniform(-4, 4), expand=True, resample=Image.BICUBIC, fillcolor=(0, 0, 0, 0))
    return place(bg, s, rng, 0.92)


def paper_photo(index: int) -> Image.Image:
    rng = random.Random(7300 + index)
    bg = table(rng, rng.choice([(150, 110, 78), (176, 140, 104), (120, 92, 70), (196, 190, 180)]))
    return place(bg, receipt(rng) if index % 2 == 0 else page(rng), rng, 0.62 if index % 2 == 0 else 0.86)


def main() -> None:
    if sys.argv[1] == "--probe":
        out = sys.argv[2]
        for i, name in enumerate(["ss-png-uc.png", "ss-png-uc-xmp.png", "ss-png-plain.png", "ss-png-date.png"]):
            make(i).save(os.path.join(out, name), "PNG", optimize=True)
        make(4).save(os.path.join(out, "ss-jpg-uc.jpg"), "JPEG", quality=90)
        return
    if sys.argv[1] in ("--papers", "--slides"):
        out, count = sys.argv[2], int(sys.argv[3])
        os.makedirs(out, exist_ok=True)
        for i in range(count):
            img = paper_photo(i) if sys.argv[1] == "--papers" else slide_photo(random.Random(9100 + i))
            img.save(os.path.join(out, f"{sys.argv[1][2:-1]}-{i:02d}.jpg"), "JPEG", quality=90)
        print(f"made {count} {sys.argv[1][2:]}")
        return
    out, count = sys.argv[1], int(sys.argv[2])
    os.makedirs(out, exist_ok=True)
    for i in range(count):
        make(i).save(os.path.join(out, f"screen-{i:02d}.png"), "PNG", optimize=True)
    print(f"made {count} screens")


if __name__ == "__main__":
    main()
