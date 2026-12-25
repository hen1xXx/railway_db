from flask import Flask
from config import Config
from app.extensions import db, login_manager
from datetime import datetime

def create_app(config_class=Config):
    app = Flask(__name__)
    app.config.from_object(config_class)

    @app.context_processor
    def inject_now():
        return {"now": datetime.now()}

    db.init_app(app)
    login_manager.init_app(app)

    from app import models  # noqa: F401
    from app.blueprints.auth import auth_bp
    from app.blueprints.main import main_bp
    from app.blueprints.dispatcher import dispatcher_bp
    from app.blueprints.admin import admin_bp

    app.register_blueprint(auth_bp)
    app.register_blueprint(main_bp)
    app.register_blueprint(dispatcher_bp)
    app.register_blueprint(admin_bp)

    return app
