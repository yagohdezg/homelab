import shutil
import logging
from pathlib import Path
from argparse import ArgumentParser

from jinja2 import Environment, FileSystemLoader


logging.basicConfig(level=logging.INFO)

ROOT = Path(__file__).parent.parent
SCRIPTS = ROOT.joinpath("scripts")
HOMELAB = ROOT.joinpath("homelab_templates")
BASE = HOMELAB.joinpath("base")
FEATURES = HOMELAB.joinpath("features")
RENDER_OUTPUT = ROOT.joinpath("rendered")
JINJA_TEMPLATES = Environment(loader=FileSystemLoader(str(HOMELAB)), trim_blocks=True, lstrip_blocks=True)

shutil.rmtree(RENDER_OUTPUT, ignore_errors=True)
RENDER_OUTPUT.mkdir(exist_ok=True)


def deploy(features: list[str]):
    vars = {
        "features": features,
        "base_files": [x.stem for x in BASE.glob("*") if x.stem != "configuration"]
    }

    for feature in features:
        feature_path = FEATURES.joinpath(f"{feature}.nix")
        if not feature_path.exists():
            logging.error(f"Feature {feature} not found")
            raise FileNotFoundError(f"Feature {feature} not found")
        
        RENDER_OUTPUT.joinpath(feature_path.name).write_text(feature_path.read_text())

    for file in BASE.glob("*"):
        file_rendrered = JINJA_TEMPLATES.get_template(str(file.relative_to(HOMELAB))).render(**vars)
        RENDER_OUTPUT.joinpath(file.name).write_text(file_rendrered)

    logging.info("Configuration successfully created")


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument(
        "--features",
        type=str,
        nargs="?",
        help="Features to deploy, comma separated",
        default=""
    )
    args = parser.parse_args()

    deploy(list(filter(None, args.features.split(","))))
