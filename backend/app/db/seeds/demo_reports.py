from __future__ import annotations

import hashlib
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from pathlib import Path

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.priority import PriorityCalculator, RoadClass
from app.db.models.report import (
    Report,
    ReportComment,
    ReportPhoto,
    ReportTimelineEntry,
)
from app.services.spatial import SpatialService
from app.services.storage import ObjectStorage, sanitize_report_key_segment

_DEMO_ASSETS_DIR = Path(__file__).resolve().parent / "demo_assets"
_FALLBACK_ASSETS_DIR = Path(__file__).resolve().parents[4] / "assets"


@dataclass(frozen=True, slots=True)
class _DemoCommentSpec:
    id: str
    text: str
    offset: timedelta
    is_original_reporter: bool = False
    is_anonymous: bool = False
    severity: int | None = None


@dataclass(frozen=True, slots=True)
class _DemoReportSpec:
    id: str
    category: str
    khmer_title: str
    english_title: str
    description: str
    khmer_location: str
    english_location: str
    lat: float
    lng: float
    road_class: RoadClass
    severity: int
    affected_citizens: int
    status: str
    khmer_agency: str
    english_agency: str
    photo_asset_path: str
    created_offset: timedelta
    province_code: str = "phnom_penh"
    khmer_province: str = "រាជធានីភ្នំពេញ"
    english_province: str = "Phnom Penh"
    crew_code: str | None = None
    dispatched_offset: timedelta | None = None
    resolved_offset: timedelta | None = None
    resolved_after_asset_path: str | None = None
    fixed_duration_khmer: str = ""
    fixed_duration_english: str = ""
    comments: tuple[_DemoCommentSpec, ...] = field(default_factory=tuple)


_DEMO_REPORTS: tuple[_DemoReportSpec, ...] = (
    _DemoReportSpec(
        id="#SC-20481",
        category="pothole",
        khmer_title="រណ្តៅផ្លូវជ្រៅ",
        english_title="Deep pothole",
        description="រណ្តៅធំ និងដក់ទឹកនៅមហាវិថីព្រះនរោត្តម ម៉ូតូជាច្រើនងាយធ្លាក់ពេលភ្លៀង",
        khmer_location="មហាវិថីព្រះនរោត្តម · សង្កាត់ផ្សារថ្មី, ខណ្ឌដូនពេញ",
        english_location="Norodom Blvd · Phsar Thmei, Daun Penh",
        lat=11.5564,
        lng=104.9282,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=11,
        status="crewDispatched",
        khmer_agency="ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)",
        english_agency="Ministry of Public Works & Transport (MPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        crew_code="B-07",
        created_offset=timedelta(hours=18),
        dispatched_offset=timedelta(minutes=25),
        comments=(
            _DemoCommentSpec(
                id="c-20481-1",
                text="រណ្តៅធំ និងដក់ទឹកនៅមហាវិថីព្រះនរោត្តម ម៉ូតូជាច្រើនងាយធ្លាក់ពេលភ្លៀង",
                offset=timedelta(0),
                is_original_reporter=True,
                severity=4,
            ),
            _DemoCommentSpec(
                id="c-20481-2",
                text=(
                    "Water completely hides the hole after heavy rain — "
                    "almost hit it on my motorbike this morning."
                ),
                offset=timedelta(hours=3, minutes=20),
                severity=4,
            ),
            _DemoCommentSpec(
                id="c-20481-3",
                text="ល្ងាចមិញកកស្ទះចរាចរណ៍ខ្លាំងដោយសាររថយន្តត្រូវគេចរណ្តៅនេះ សូមជួសជុលឆាប់ៗ",
                offset=timedelta(hours=7, minutes=45),
                is_anonymous=True,
                severity=5,
            ),
        ),
    ),
    _DemoReportSpec(
        id="#SC-20519",
        category="pothole",
        khmer_title="រណ្តៅផ្លូវគ្រោះថ្នាក់ខ្លាំង",
        english_title="Critical Road Crater",
        description="រណ្តៅជ្រៅខ្លាំងលើមហាវិថីព្រះមុនីវង្ស បង្កគ្រោះថ្នាក់ដល់អ្នកជិះម៉ូតូ",
        khmer_location="មហាវិថីព្រះមុនីវង្ស · សង្កាត់បឹងរាំង, ខណ្ឌដូនពេញ",
        english_location="Monivong Blvd · Boeung Raing, Daun Penh",
        lat=11.5620,
        lng=104.9228,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=5,
        affected_citizens=18,
        status="submitted",
        khmer_agency="ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)",
        english_agency="Ministry of Public Works & Transport (MPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        created_offset=timedelta(hours=6),
        comments=(
            _DemoCommentSpec(
                id="c-20519-1",
                text="រណ្តៅជ្រៅខ្លាំងលើមហាវិថីព្រះមុនីវង្ស បង្កគ្រោះថ្នាក់ដល់អ្នកជិះម៉ូតូ",
                offset=timedelta(0),
                is_original_reporter=True,
                severity=5,
            ),
            _DemoCommentSpec(
                id="c-20519-2",
                text=(
                    "Crater is nearly 30 cm deep right in the motorbike lane near the intersection."
                ),
                offset=timedelta(hours=1, minutes=40),
                severity=5,
            ),
            _DemoCommentSpec(
                id="c-20519-3",
                text="ម៉ូតូ ២ គ្រឿងទើបតែដួលពេលយប់មិញ ព្រោះមើលមិនច្បាស់",
                offset=timedelta(hours=3, minutes=15),
                is_anonymous=True,
                severity=5,
            ),
        ),
    ),
    _DemoReportSpec(
        id="#SC-20377",
        category="streetlight",
        khmer_title="ភ្លើងផ្លូវខូច",
        english_title="Broken streetlight",
        description="ភ្លើងផ្លូវមិនភ្លឺ ៣ បង្គោល ងងឹតពេលយប់",
        khmer_location="មហាវិថីកម្ពុជាក្រោម · សង្កាត់មិត្តភាព, ខណ្ឌ ៧ មករា",
        english_location="Kampuchea Krom Blvd · Mittapheap, 7 Makara",
        lat=11.5656,
        lng=104.9142,
        road_class=RoadClass.SECONDARY,
        severity=3,
        affected_citizens=4,
        status="scheduled",
        khmer_agency="អគ្គិសនីកម្ពុជា (EDC)",
        english_agency="Electricité du Cambodge (EDC)",
        photo_asset_path="assets/streetlight.jpg",
        created_offset=timedelta(hours=29),
        comments=(
            _DemoCommentSpec(
                id="c-20377-1",
                text="ភ្លើងផ្លូវមិនភ្លឺ ៣ បង្គោល ងងឹតពេលយប់",
                offset=timedelta(0),
                is_original_reporter=True,
                severity=3,
            ),
            _DemoCommentSpec(
                id="c-20377-2",
                text="Very dark stretch after 7 PM near the pedestrian crossing.",
                offset=timedelta(hours=5),
                severity=3,
            ),
        ),
    ),
    _DemoReportSpec(
        id="#SC-20512",
        category="drain",
        khmer_title="លូស្ទះ និងលិចទឹក",
        english_title="Clogged drain",
        description="លូស្ទះសំរាម ធ្វើឲ្យទឹកដក់លិចផ្លូវពេលភ្លៀង",
        khmer_location="ផ្លូវលេខ ២៨៩ · សង្កាត់បឹងកក់ ១, ខណ្ឌទួលគោក",
        english_location="Street 289 · Boeung Kak 1, Toul Kork",
        lat=11.5730,
        lng=104.8990,
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=6,
        status="submitted",
        khmer_agency="មន្ទីរសាធារណការ និងប្រព័ន្ធលូ រាជធានីភ្នំពេញ",
        english_agency="Dept. of Public Works & Drainage (PPCH)",
        photo_asset_path="assets/drain.jpg",
        created_offset=timedelta(hours=4),
        comments=(
            _DemoCommentSpec(
                id="c-20512-1",
                text="លូស្ទះសំរាម ធ្វើឲ្យទឹកដក់លិចផ្លូវពេលភ្លៀង",
                offset=timedelta(0),
                is_original_reporter=True,
                severity=3,
            ),
            _DemoCommentSpec(
                id="c-20512-2",
                text="Drain grate is packed with plastic bags; water stays stagnant for hours.",
                offset=timedelta(hours=1, minutes=30),
                severity=4,
            ),
        ),
    ),
    _DemoReportSpec(
        id="#SC-20290",
        category="pothole",
        khmer_title="ជួសជុលរណ្តៅផ្លូវរួចរាល់",
        english_title="Repaired pothole",
        description="រណ្តៅផ្លូវជិតសាលារៀនត្រូវបានជួសជុល និងចាក់កៅស៊ូឡើងវិញ",
        khmer_location="ផ្លូវលេខ ៣១០ · សង្កាត់បឹងកេងកង ១, ខណ្ឌបឹងកេងកង",
        english_location="Street 310 · BKK 1, Boeung Keng Kang",
        lat=11.5498,
        lng=104.9210,
        road_class=RoadClass.COMMERCIAL,
        severity=4,
        affected_citizens=9,
        status="resolved",
        khmer_agency="ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)",
        english_agency="Ministry of Public Works & Transport (MPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        resolved_after_asset_path="assets/pothole-after.jpg",
        crew_code="B-07",
        created_offset=timedelta(days=3),
        resolved_offset=timedelta(days=1),
        fixed_duration_khmer="ជួសជុលរួចក្នុង ២ ថ្ងៃ",
        fixed_duration_english="Fixed in 2 days",
    ),
    _DemoReportSpec(
        id="#SC-20521",
        category="trash",
        khmer_title="គំនរសំរាមខុសច្បាប់",
        english_title="Illegal Waste Dumping",
        description="មានគំនរសំរាមចោលក្បែរចិញ្ចើមផ្លូវក្បែរផ្សារថ្មី មានក្លិនស្អុយ និងបិទផ្លូវដើរ",
        khmer_location="ផ្លូវលេខ ១៣០ · សង្កាត់ផ្សារថ្មី, ខណ្ឌដូនពេញ",
        english_location="Street 130 · Phsar Thmei, Daun Penh",
        lat=11.5692,
        lng=104.9221,
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=5,
        status="submitted",
        khmer_agency="រដ្ឋបាលខណ្ឌដូនពេញ និងសេវាប្រមូលសំរាម",
        english_agency="Khan Daun Penh Admin & Waste Management",
        photo_asset_path="assets/trash.jpg",
        created_offset=timedelta(minutes=42),
    ),
    _DemoReportSpec(
        id="#SC-20522",
        category="streetlight",
        khmer_title="ភ្លើងផ្លូវមិនភ្លឺ",
        english_title="Broken Streetlight",
        description="ភ្លើងផ្លូវរលត់ ២ បង្គោលតាមផ្លូវលេខ ៥១ ងងឹតខ្លាំងពេលយប់",
        khmer_location="ផ្លូវលេខ ៥១ · សង្កាត់បឹងកេងកង ១, ខណ្ឌបឹងកេងកង",
        english_location="Street 51 · BKK 1, Boeung Keng Kang",
        lat=11.5522,
        lng=104.9255,
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=7,
        status="scheduled",
        khmer_agency="អគ្គិសនីកម្ពុជា (EDC)",
        english_agency="Electricité du Cambodge (EDC)",
        photo_asset_path="assets/streetlight.jpg",
        created_offset=timedelta(hours=2),
    ),
    _DemoReportSpec(
        id="#SC-20523",
        category="trash",
        khmer_title="គំនរសំរាមខុសច្បាប់",
        english_title="Illegal Waste Dumping",
        description="សំរាមគរច្រើននៅក្បែរផ្សារទួលទំពូង ប៉ះពាល់សោភ័ណភាព និងបិទផ្លូវថ្មើរជើង",
        khmer_location="ផ្លូវលេខ ២៧១ · សង្កាត់ទួលទំពូង ២, ខណ្ឌចំការមន",
        english_location="Street 271 · Toul Tompoung, Chamkarmon",
        lat=11.5415,
        lng=104.9110,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=9,
        status="submitted",
        khmer_agency="រដ្ឋបាលខណ្ឌចំការមន និងសេវាប្រមូលសំរាម",
        english_agency="Khan Chamkarmon Admin & Waste Management",
        photo_asset_path="assets/trash.jpg",
        created_offset=timedelta(hours=3),
    ),
    _DemoReportSpec(
        id="#SC-20524",
        category="streetlight",
        khmer_title="ភ្លើងផ្លូវខូចពេលយប់",
        english_title="Dark Roadway Streetlights",
        description="ភ្លើងបំភ្លឺផ្លូវមហាវិថីសហព័ន្ធរុស្ស៊ីមិនភ្លឺ ៤ បង្គោល បង្កគ្រោះថ្នាក់ចរាចរណ៍",
        khmer_location="មហាវិថីសហព័ន្ធរុស្ស៊ី · សង្កាត់ទឹកថ្លា, ខណ្ឌសែនសុខ",
        english_location="Russian Federation Blvd · Teuk Thla, Sen Sok",
        lat=11.5680,
        lng=104.8810,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=12,
        status="scheduled",
        khmer_agency="អគ្គិសនីកម្ពុជា (EDC)",
        english_agency="Electricité du Cambodge (EDC)",
        photo_asset_path="assets/streetlight.jpg",
        created_offset=timedelta(hours=5),
    ),
    _DemoReportSpec(
        id="#SC-20518",
        category="pothole",
        khmer_title="រណ្តៅផ្លូវជាតិ ៦A",
        english_title="Deep Pothole on NR6A",
        description="រណ្តៅផ្លូវធំនៅលើផ្លូវជាតិលេខ ៦A ធ្វើឲ្យរថយន្ត និងម៉ូតូបន្ថយល្បឿនភ្លាមៗ",
        khmer_location="ផ្លូវជាតិលេខ ៦A · សង្កាត់ជ្រោយចង្វារ, ខណ្ឌជ្រោយចង្វារ",
        english_location="National Road 6A · Chroy Changvar, Chroy Changvar",
        lat=11.5845,
        lng=104.9335,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=10,
        status="crewDispatched",
        khmer_agency="ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)",
        english_agency="Ministry of Public Works & Transport (MPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        crew_code="C-03",
        created_offset=timedelta(hours=8),
        dispatched_offset=timedelta(hours=1),
    ),
    _DemoReportSpec(
        id="#SC-20515",
        category="drain",
        khmer_title="លូស្ទះ និងលិចទឹកផ្លូវជាតិ ១",
        english_title="Blocked Drain on NR1",
        description="លូស្ទះសំរាម ទឹកដក់លិចផ្លូវជាតិលេខ ១ នៅពេលភ្លៀងធ្លាក់ខ្លាំង",
        khmer_location="ផ្លូវជាតិលេខ ១ · សង្កាត់ច្បារអំពៅ ១, ខណ្ឌច្បារអំពៅ",
        english_location="National Road 1 · Chbar Ampov 1, Chbar Ampov",
        lat=11.5290,
        lng=104.9380,
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=8,
        status="submitted",
        khmer_agency="មន្ទីរសាធារណការ និងប្រព័ន្ធលូ រាជធានីភ្នំពេញ",
        english_agency="Dept. of Public Works & Drainage (PPCH)",
        photo_asset_path="assets/drain.jpg",
        created_offset=timedelta(hours=11),
    ),
    _DemoReportSpec(
        id="#SC-20510",
        category="trash",
        khmer_title="គំនរសំរាមតាមផ្លូវវេងស្រេង",
        english_title="Roadside Garbage Pile on Veng Sreng",
        description="មានគំនរសំរាមធំចោលក្បែរផ្លូវវេងស្រេង បង្កក្លិនស្អុយដល់ប្រជាពលរដ្ឋ",
        khmer_location="ផ្លូវវេងស្រេង · សង្កាត់ស្ទឹងមានជ័យ, ខណ្ឌមានជ័យ",
        english_location="Veng Sreng Blvd · Stung Meanchey, Meanchey",
        lat=11.5315,
        lng=104.8920,
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=6,
        status="scheduled",
        khmer_agency="រដ្ឋបាលខណ្ឌមានជ័យ និងសេវាប្រមូលសំរាម",
        english_agency="Khan Meanchey Admin & Waste Management",
        photo_asset_path="assets/trash.jpg",
        created_offset=timedelta(hours=14),
    ),
    _DemoReportSpec(
        id="#SC-20506",
        category="drain",
        khmer_title="លូស្ទះជិតសាលារៀន",
        english_title="Flooded Drain Near School",
        description="លូបង្ហូរទឹកស្ទះនៅសង្កាត់ទួលសង្កែ ១ ធ្វើឲ្យទឹកលិចផ្លូវសិស្សទៅសាលា",
        khmer_location="ផ្លូវជាតិលេខ ៥ · សង្កាត់ទួលសង្កែ ១, ខណ្ឌឫស្សីកែវ",
        english_location="National Road 5 · Toul Sangke 1, Russey Keo",
        lat=11.5920,
        lng=104.9125,
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=5,
        status="submitted",
        khmer_agency="មន្ទីរសាធារណការ និងប្រព័ន្ធលូ រាជធានីភ្នំពេញ",
        english_agency="Dept. of Public Works & Drainage (PPCH)",
        photo_asset_path="assets/drain.jpg",
        created_offset=timedelta(days=1, hours=3),
    ),
    _DemoReportSpec(
        id="#SC-20531",
        category="pothole",
        khmer_title="រណ្តៅផ្លូវជ្រៅមហាវិថីស៊ីវុត្ថា",
        english_title="Deep Pothole on Sivutha Blvd",
        description="រណ្តៅផ្លូវធំនៅលើមហាវិថីស៊ីវុត្ថា ក្រុងសៀមរាប មានទឹកដក់ពេលភ្លៀង និងគ្រោះថ្នាក់ដល់ម៉ូតូ",
        khmer_location="មហាវិថីស៊ីវុត្ថា · សង្កាត់ស្វាយដង្គំ, ក្រុងសៀមរាប, ខេត្តសៀមរាប",
        english_location="Sivutha Blvd · Svay Dangkum, Krong Siem Reap, Siem Reap",
        lat=13.3578,
        lng=103.8548,
        province_code="siem_reap",
        khmer_province="ខេត្តសៀមរាប",
        english_province="Siem Reap",
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=11,
        status="scheduled",
        khmer_agency="មន្ទីរសាធារណការ និងដឹកជញ្ជូន ខេត្តសៀមរាប (DPWT)",
        english_agency="Dept. of Public Works & Transport · Siem Reap (DPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        created_offset=timedelta(hours=4),
        comments=(
            _DemoCommentSpec(
                id="c-20531-1",
                text="រណ្តៅផ្លូវធំនៅលើមហាវិថីស៊ីវុត្ថា ក្រុងសៀមរាប មានទឹកដក់ពេលភ្លៀង និងគ្រោះថ្នាក់ដល់ម៉ូតូ",
                offset=timedelta(0),
                is_original_reporter=True,
                severity=4,
            ),
            _DemoCommentSpec(
                id="c-20531-2",
                text=(
                    "Tuk-tuks have to swerve into oncoming traffic to avoid this hole "
                    "near Pub Street."
                ),
                offset=timedelta(hours=1, minutes=50),
                severity=4,
            ),
        ),
    ),
    _DemoReportSpec(
        id="#SC-20532",
        category="streetlight",
        khmer_title="ភ្លើងផ្លូវរលត់តាមផ្លូវជាតិ ៦",
        english_title="Dark Streetlights on National Road 6",
        description="បង្គោលភ្លើងបំភ្លឺផ្លូវ ៣ ដើមមិនភ្លឺនៅសង្កាត់ស្លក្រាម ក្រុងសៀមរាប ងងឹតពេលយប់",
        khmer_location="ផ្លូវជាតិលេខ ៦ · សង្កាត់ស្លក្រាម, ក្រុងសៀមរាប, ខេត្តសៀមរាប",
        english_location="National Road 6 · Sla Kram, Krong Siem Reap, Siem Reap",
        lat=13.3665,
        lng=103.8640,
        province_code="siem_reap",
        khmer_province="ខេត្តសៀមរាប",
        english_province="Siem Reap",
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=6,
        status="submitted",
        khmer_agency="អគ្គិសនីកម្ពុជា · សាខាខេត្តសៀមរាប (EDC)",
        english_agency="Electricité du Cambodge · Siem Reap (EDC)",
        photo_asset_path="assets/streetlight.jpg",
        created_offset=timedelta(hours=6),
    ),
    _DemoReportSpec(
        id="#SC-20533",
        category="drain",
        khmer_title="លូស្ទះ និងទឹកជន់ផ្លូវឯករាជ្យ",
        english_title="Flooded Drain on Ekareach St",
        description="លូបង្ហូរទឹកស្ទះសំរាមតាមផ្លូវឯករាជ្យ សង្កាត់លេខ ៤ ក្រុងព្រះសីហនុ",
        khmer_location="ផ្លូវឯករាជ្យ · សង្កាត់លេខ ៤, ក្រុងព្រះសីហនុ, ខេត្តព្រះសីហនុ",
        english_location="Ekareach St · Sangkat 4, Krong Preah Sihanouk, Preah Sihanouk",
        lat=10.6253,
        lng=103.5236,
        province_code="preah_sihanouk",
        khmer_province="ខេត្តព្រះសីហនុ",
        english_province="Preah Sihanouk",
        road_class=RoadClass.MAJOR_ARTERY,
        severity=4,
        affected_citizens=9,
        status="crewDispatched",
        khmer_agency="មន្ទីរសាធារណការ និងប្រព័ន្ធលូ ខេត្តព្រះសីហនុ",
        english_agency="Preah Sihanouk Public Works & Drainage",
        photo_asset_path="assets/drain.jpg",
        crew_code="SHV-02",
        created_offset=timedelta(hours=7),
        dispatched_offset=timedelta(hours=1),
    ),
    _DemoReportSpec(
        id="#SC-20534",
        category="pothole",
        khmer_title="ផ្លូវខូចជិតផ្សារណាត់បាត់ដំបង",
        english_title="Broken Asphalt Near Psar Nat",
        description="ផ្ទៃផ្លូវប្រេះ និងមានរណ្តៅធំលើផ្លូវលេខ ៣ សង្កាត់ស្វាយប៉ោ ក្រុងបាត់ដំបង",
        khmer_location="ផ្លូវលេខ ៣ · សង្កាត់ស្វាយប៉ោ, ក្រុងបាត់ដំបង, ខេត្តបាត់ដំបង",
        english_location="Street 3 · Svay Por, Krong Battambang, Battambang",
        lat=13.0992,
        lng=103.1995,
        province_code="battambang",
        khmer_province="ខេត្តបាត់ដំបង",
        english_province="Battambang",
        road_class=RoadClass.COMMERCIAL,
        severity=4,
        affected_citizens=8,
        status="submitted",
        khmer_agency="មន្ទីរសាធារណការ និងដឹកជញ្ជូន ខេត្តបាត់ដំបង (DPWT)",
        english_agency="Dept. of Public Works & Transport · Battambang (DPWT)",
        photo_asset_path="assets/pothole-before.jpg",
        created_offset=timedelta(hours=10),
    ),
    _DemoReportSpec(
        id="#SC-20535",
        category="trash",
        khmer_title="គំនរសំរាមតាមដងព្រែកកំពត",
        english_title="Riverside Waste Pile in Kampot",
        description="សំរាមគរច្រើនក្បែរផ្លូវជាតិលេខ ៣ សង្កាត់កំពង់កណ្តាល ក្រុងកំពត",
        khmer_location="ផ្លូវជាតិលេខ ៣ · សង្កាត់កំពង់កណ្តាល, ក្រុងកំពត, ខេត្តកំពត",
        english_location="National Road 3 · Kampong Kandal, Krong Kampot, Kampot",
        lat=10.6112,
        lng=104.1806,
        province_code="kampot",
        khmer_province="ខេត្តកំពត",
        english_province="Kampot",
        road_class=RoadClass.COMMERCIAL,
        severity=3,
        affected_citizens=5,
        status="submitted",
        khmer_agency="រដ្ឋបាលក្រុងកំពត និងសេវាប្រមូលសំរាម (កំពត)",
        english_agency="Krong Kampot Admin & Waste Management (Kampot)",
        photo_asset_path="assets/trash.jpg",
        created_offset=timedelta(hours=16),
    ),
)


def _resolve_asset_bytes(asset_path: str) -> bytes | None:
    filename = Path(asset_path).name
    for base_dir in (_DEMO_ASSETS_DIR, _FALLBACK_ASSETS_DIR):
        candidate = base_dir / filename
        if candidate.is_file():
            return candidate.read_bytes()
    return None


def _build_timeline_entries(
    spec: _DemoReportSpec,
    *,
    created_at: datetime,
    now: datetime,
    level: int,
    khmer_sla: str,
    english_sla: str,
) -> list[ReportTimelineEntry]:
    is_scheduled = spec.status in {"scheduled", "crewDispatched", "resolved"}
    is_dispatched = spec.status in {"crewDispatched", "resolved"}
    is_resolved = spec.status == "resolved"
    crew = spec.crew_code or "B-07"
    dispatched_ts = (
        now - spec.dispatched_offset
        if spec.dispatched_offset is not None
        else created_at + timedelta(hours=2)
    )
    resolved_ts = (
        now - spec.resolved_offset
        if spec.resolved_offset is not None
        else created_at + timedelta(days=2)
    )
    return [
        ReportTimelineEntry(
            report_id=spec.id,
            stage="submitted",
            khmer_title="បានទទួល",
            english_title="Received",
            khmer_subtitle=spec.khmer_agency,
            english_subtitle=spec.english_agency,
            complete=True,
            timestamp=created_at,
        ),
        ReportTimelineEntry(
            report_id=spec.id,
            stage="scheduled",
            khmer_title="បានផ្ទៀងផ្ទាត់ និងកំណត់អាទិភាព",
            english_title="Verified & prioritised",
            khmer_subtitle=f"P{level} · {khmer_sla}",
            english_subtitle=f"P{level} · {english_sla}",
            complete=is_scheduled,
            timestamp=created_at + timedelta(hours=1),
        ),
        ReportTimelineEntry(
            report_id=spec.id,
            stage="crewDispatched",
            khmer_title="ក្រុមជួសជុលនៅទីតាំង",
            english_title="Crew on-site",
            khmer_subtitle=(
                f"ក្រុម {crew} កំពុងចុះដោះស្រាយ" if is_dispatched else "រង់ចាំការចាត់តាំងក្រុមជួសជុល"
            ),
            english_subtitle=(
                f"Crew {crew} on-site" if is_dispatched else "Awaiting crew dispatch"
            ),
            complete=is_dispatched,
            timestamp=dispatched_ts,
        ),
        ReportTimelineEntry(
            report_id=spec.id,
            stage="resolved",
            khmer_title="បានដោះស្រាយ",
            english_title="Resolved",
            khmer_subtitle=(
                spec.fixed_duration_khmer or "ជួសជុលរួចរាល់"
                if is_resolved
                else "រង់ចាំរូបភាពបញ្ជាក់ក្រោយជួសជុល"
            ),
            english_subtitle=(
                spec.fixed_duration_english or "Fixed & verified"
                if is_resolved
                else "Awaiting After photo proof"
            ),
            complete=is_resolved,
            timestamp=resolved_ts,
        ),
    ]


async def seed_demo_reports(
    session: AsyncSession,
    *,
    storage: ObjectStorage | None = None,
) -> dict[str, int]:
    """Idempotently seed the 18 Flutter demo reports and their photo assets."""
    existing_ids = set(
        (
            await session.execute(
                sa.select(Report.id).where(Report.id.in_([s.id for s in _DEMO_REPORTS]))
            )
        )
        .scalars()
        .all()
    )

    now = datetime.now(UTC)
    reports_inserted = 0
    photos_uploaded = 0

    for spec in _DEMO_REPORTS:
        if spec.id in existing_ids:
            continue

        created_at = now - spec.created_offset
        resolved_at = (
            now - spec.resolved_offset
            if spec.status == "resolved" and spec.resolved_offset is not None
            else None
        )
        breakdown = PriorityCalculator.calculate(
            traffic_score=spec.road_class.traffic_score,
            severity_score=spec.severity,
            report_count=spec.affected_citizens,
        )

        safe_segment = sanitize_report_key_segment(spec.id)
        before_bytes = _resolve_asset_bytes(spec.photo_asset_path)
        before_storage_key: str | None = None
        before_sha: str | None = None
        if before_bytes is not None:
            before_sha = hashlib.sha256(before_bytes).hexdigest()
            if storage is not None:
                before_name = Path(spec.photo_asset_path).name
                before_storage_key = f"reports/{safe_segment}/demo-{before_name}"
                if not await storage.exists(before_storage_key):
                    await storage.put(before_storage_key, before_bytes, content_type="image/jpeg")
                    photos_uploaded += 1

        after_resolved_key = spec.resolved_after_asset_path
        if spec.resolved_after_asset_path:
            after_bytes = _resolve_asset_bytes(spec.resolved_after_asset_path)
            if after_bytes is not None and storage is not None:
                after_storage_key = (
                    f"reports/{safe_segment}/after/demo-{Path(spec.resolved_after_asset_path).name}"
                )
                if not await storage.exists(after_storage_key):
                    await storage.put(after_storage_key, after_bytes, content_type="image/jpeg")
                    photos_uploaded += 1
                after_resolved_key = after_storage_key

        report = Report(
            id=spec.id,
            category=spec.category,
            khmer_title=spec.khmer_title,
            english_title=spec.english_title,
            description=spec.description,
            khmer_location=spec.khmer_location,
            english_location=spec.english_location,
            lat=spec.lat,
            lng=spec.lng,
            geom=SpatialService.to_wkt_point(spec.lat, spec.lng),
            province_code=spec.province_code,
            khmer_province=spec.khmer_province,
            english_province=spec.english_province,
            road_class=spec.road_class.value,
            severity=spec.severity,
            affected_citizens=spec.affected_citizens,
            priority_raw=breakdown.raw_score,
            priority_level=breakdown.level,
            status=spec.status,
            khmer_agency=spec.khmer_agency,
            english_agency=spec.english_agency,
            is_anonymous=False,
            exif_stripped=True,
            crew_code=spec.crew_code,
            resolved_after_object_key=after_resolved_key,
            before_date_label=created_at.strftime("%Y-%m-%d"),
            after_date_label=resolved_at.strftime("%Y-%m-%d") if resolved_at else "",
            fixed_duration_khmer=spec.fixed_duration_khmer,
            fixed_duration_english=spec.fixed_duration_english,
            resolved_at=resolved_at,
            created_at=created_at,
            updated_at=resolved_at or created_at,
        )
        session.add(report)
        session.add(
            ReportPhoto(
                report_id=spec.id,
                object_key=spec.photo_asset_path,
                storage_key=before_storage_key,
                content_type="image/jpeg",
                size_bytes=len(before_bytes) if before_bytes is not None else None,
                photo_sha256=before_sha,
                is_after_proof=False,
                exif_stripped=True,
            )
        )
        session.add_all(
            _build_timeline_entries(
                spec,
                created_at=created_at,
                now=now,
                level=breakdown.level,
                khmer_sla=breakdown.khmer_sla,
                english_sla=breakdown.english_sla,
            )
        )
        for comment in spec.comments:
            session.add(
                ReportComment(
                    id=comment.id,
                    report_id=spec.id,
                    text=comment.text,
                    is_original_reporter=comment.is_original_reporter,
                    is_anonymous=comment.is_anonymous,
                    severity=comment.severity,
                    created_at=created_at + comment.offset,
                    updated_at=created_at + comment.offset,
                )
            )
        reports_inserted += 1

    if reports_inserted > 0:
        await session.commit()

    return {
        "reports_inserted": reports_inserted,
        "photos_uploaded": photos_uploaded,
        "total_demo_reports": len(_DEMO_REPORTS),
    }
