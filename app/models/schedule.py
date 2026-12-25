from datetime import datetime
from sqlalchemy import String, Integer, Boolean, DateTime, ForeignKey, UniqueConstraint, CheckConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.extensions import db


class Trip(db.Model):
    __tablename__ = "trips"
    __table_args__ = (
        CheckConstraint("planned_arrival > planned_departure", name="ck_trip_dates"),
        CheckConstraint(
            "status IN ('По расписанию', 'Задержан', 'Отправлен', 'Прибыл', 'Отменен')",
            name="ck_trip_status"
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    route_id: Mapped[int] = mapped_column(ForeignKey("routes.id"), nullable=False)
    train_id: Mapped[int] = mapped_column(ForeignKey("trains.id"), nullable=False)
    planned_departure: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    planned_arrival: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    actual_departure: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    actual_arrival: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    status: Mapped[str] = mapped_column(String(20), default="По расписанию", nullable=False)

    route: Mapped["Route"] = relationship()
    train: Mapped["Train"] = relationship()
    seats: Mapped[list["TripSeat"]] = relationship(back_populates="trip", cascade="all, delete-orphan")


class TripSeat(db.Model):
    __tablename__ = "trip_seats"
    __table_args__ = (
        UniqueConstraint("trip_id", "carriage_id", "seat_number", name="uq_trip_carriage_seat"),
        CheckConstraint("seat_number > 0", name="ck_seat_num_positive"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    trip_id: Mapped[int] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), nullable=False)
    carriage_id: Mapped[int] = mapped_column(ForeignKey("carriages.id"), nullable=False)
    seat_number: Mapped[int] = mapped_column(Integer, nullable=False)
    is_occupied: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)

    trip: Mapped["Trip"] = relationship(back_populates="seats")
    carriage: Mapped["Carriage"] = relationship()