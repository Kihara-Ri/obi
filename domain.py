"""账本领域规则的兼容入口。内部模块直接依赖规则的定义处，避免回引此文件。"""
# 保留旧入口暴露的标准库名称，兼容已有工具脚本。
from datetime import date
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
import math
import re
from urllib.parse import urlsplit

from domain_common import (
    ConflictError, EngineConflictError, EngineValidationError, ModuleDisabledError,
    NotFoundError, ValidationError, day, money, number,
)
from domain_accounting import (
    BATCH_SUFFIXES, allocate, batch_code, copy_label, cost, label_order, sale_prices,
    set_return_postage, set_sale_amount, ship_share,
)
from domain_listing import clean_listing, clean_listing_details
from domain_record import (
    COVER_URL_RE, GRADES, PACKAGING_ROLES, STATUSES, VINYL_CHOICES,
    clean_packaging, clean_record, clean_vinyl, validate_packaging_photos,
)
from domain_release import (
    MEDIA, REGION_CODES, RELEASE_FIELDS, clean_medium, clean_release_info,
    digital_release, medium_accepts, medium_of, region_code, release_medium,
)
from domain_settings import (
    MODULE_NAMES, SHOWCASE_ID_RE, clean_modules, clean_showcase_group,
    clean_showcase_groups, clean_start_page,
)
