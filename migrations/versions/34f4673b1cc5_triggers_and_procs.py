"""triggers_and_procs

Revision ID: 34f4673b1cc5
Revises: 1c784b820727
Create Date: 2026-11-25 21:37:19.693800

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '34f4673b1cc5'
down_revision: Union[str, Sequence[str], None] = '1c784b820727'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
