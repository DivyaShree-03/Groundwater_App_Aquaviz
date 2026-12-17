"""Rule data for AquaViz crop guidance. Data only, no logic.

Water ranges (fao_range_mm, mm per total growing period) come from the FAO
Irrigation Water Management Training Manual No. 3, Table 5. Crops with
fao_range_mm = None have no FAO range here: their water_need needs expert
confirmation.
"""

RULES_VERSION = "crop-guidance-rules-1.0.0"

SEASON_BY_MONTH = {
    1: "Rabi", 2: "Rabi", 3: "Zaid", 4: "Zaid", 5: "Zaid", 6: "Kharif",
    7: "Kharif", 8: "Kharif", 9: "Kharif", 10: "Kharif", 11: "Rabi", 12: "Rabi",
}

SEASON_INFO = {
    "Kharif": {"months": "June to October", "note": "Monsoon season; rain supports crops and recharges groundwater."},
    "Rabi": {"months": "November to February", "note": "Cool, dry winter season; crops rely on stored moisture and irrigation."},
    "Zaid": {"months": "March to May", "note": "Hot, dry summer season; water demand is high and recharge is low."},
}

TRANSITION_HINT = {
    10: "Rabi sowing begins.",
    2: "Zaid sowing begins.",
    5: "Kharif sowing begins.",
}

# Metres below ground: min_m inclusive, max_m exclusive (None = no upper limit).
DEPTH_BANDS = [
    {"name": "High", "level": 4, "min_m": 0, "max_m": 5, "meaning": "Water is close to the surface and easy to pump."},
    {"name": "Moderate", "level": 3, "min_m": 5, "max_m": 10, "meaning": "Water is reasonably accessible; use it with care."},
    {"name": "Limited", "level": 2, "min_m": 10, "max_m": 20, "meaning": "Water is fairly deep; avoid wasteful irrigation."},
    {"name": "Low", "level": 1, "min_m": 20, "max_m": 40, "meaning": "Water is deep and costly to pump."},
    {"name": "Very low", "level": 0, "min_m": 40, "max_m": None, "meaning": "Water is very deep and scarce."},
]

SEASON_ADJUSTMENT = {"Kharif": 1, "Rabi": 0, "Zaid": -1}

# Keyed by effective level (depth band level plus season adjustment).
ALLOWED_NEEDS = {
    4: ("High", "Medium", "Low"),
    3: ("Medium", "Low"),
    2: ("Medium", "Low"),
    1: ("Low",),
    0: ("Low",),
}

MAX_PLAUSIBLE_DEPTH_M = 200



CROPS = [
    {"crop": "Rice", "season": "Kharif", "water_need": "High", "fao_range_mm": (450, 700), "why": "Keeping the field flooded loses extra water."},
    {"crop": "Sugarcane", "season": "Kharif", "water_need": "High", "fao_range_mm": (1500, 2500), "why": "Stays in the field a long time and uses a lot of water."},
    {"crop": "Cotton", "season": "Kharif", "water_need": "High", "fao_range_mm": (700, 1300), "why": "Stays in the field for a long season."},
    {"crop": "Maize", "season": "Kharif", "water_need": "Medium", "fao_range_mm": (500, 800), "why": "Needs enough water at flowering."},
    {"crop": "Soybean", "season": "Kharif", "water_need": "Medium", "fao_range_mm": (450, 700), "why": "Grows well with monsoon rain."},
    {"crop": "Groundnut", "season": "Kharif", "water_need": "Medium", "fao_range_mm": (500, 700), "why": "Needs moisture at pegging and pod filling."},
    {"crop": "Jowar", "season": "Kharif", "water_need": "Low", "fao_range_mm": (450, 650), "why": "Hardy, drought-tolerant cereal."},
    {"crop": "Bajra", "season": "Kharif", "water_need": "Low", "fao_range_mm": (450, 650), "why": "Very drought-tolerant millet."},
    {"crop": "Ragi", "season": "Kharif", "water_need": "Low", "fao_range_mm": None, "why": "Hardy millet often grown rainfed."},
    {"crop": "Moong", "season": "Kharif", "water_need": "Low", "fao_range_mm": (300, 500), "why": "Short-duration pulse."},
    {"crop": "Urad", "season": "Kharif", "water_need": "Low", "fao_range_mm": (300, 500), "why": "Short-duration pulse."},
    {"crop": "Tur", "season": "Kharif", "water_need": "Low", "fao_range_mm": None, "why": "Deep-rooted pulse that tolerates dry spells."},
    {"crop": "Potato", "season": "Rabi", "water_need": "High", "fao_range_mm": (500, 700), "why": "Needs frequent irrigation."},
    {"crop": "Onion", "season": "Rabi", "water_need": "High", "fao_range_mm": (350, 550), "why": "Shallow roots need frequent irrigation."},
    {"crop": "Wheat", "season": "Rabi", "water_need": "Medium", "fao_range_mm": (450, 650), "why": "Needs several irrigations at key growth stages."},
    {"crop": "Sunflower", "season": "Rabi", "water_need": "Medium", "fao_range_mm": (600, 1000), "why": "Deep roots help it find moisture."},
    {"crop": "Chickpea", "season": "Rabi", "water_need": "Low", "fao_range_mm": None, "why": "Grows largely on stored soil moisture."},
    {"crop": "Mustard", "season": "Rabi", "water_need": "Low", "fao_range_mm": None, "why": "Needs few irrigations."},
    {"crop": "Lentil", "season": "Rabi", "water_need": "Low", "fao_range_mm": None, "why": "Needs little irrigation."},
    {"crop": "Barley", "season": "Rabi", "water_need": "Low", "fao_range_mm": (450, 650), "why": "Tolerates dry conditions better than wheat."},
    {"crop": "Pea", "season": "Rabi", "water_need": "Low", "fao_range_mm": (350, 500), "why": "Short crop with modest water use."},
    {"crop": "Summer paddy", "season": "Zaid", "water_need": "High", "fao_range_mm": (450, 700), "why": "Standing water in summer heat means large losses."},
    {"crop": "Watermelon", "season": "Zaid", "water_need": "Medium", "fao_range_mm": (400, 600), "why": "Grown in the hot season."},
    {"crop": "Muskmelon", "season": "Zaid", "water_need": "Medium", "fao_range_mm": (400, 600), "why": "Grown in the hot season."},
    {"crop": "Cucumber", "season": "Zaid", "water_need": "Medium", "fao_range_mm": None, "why": "Needs regular, light irrigation."},
    {"crop": "Tomato", "season": "Zaid", "water_need": "Medium", "fao_range_mm": (400, 800), "why": "Needs regular irrigation."},
    {"crop": "Moong", "season": "Zaid", "water_need": "Low", "fao_range_mm": (300, 500), "why": "Short-duration summer pulse."},
    {"crop": "Fodder sorghum", "season": "Zaid", "water_need": "Low", "fao_range_mm": (450, 650), "why": "Hardy fodder crop that tolerates heat."},
]

DISCLAIMER = (
    "General guidance from groundwater depth and season only. Check local soil, "
    "rainfall, market prices and advice from the agriculture department or Krishi "
    "Vigyan Kendra before sowing."
)
