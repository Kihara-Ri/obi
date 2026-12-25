"""个人账号暂时没有第三个 App ID 时构建含小组件的真机包。源项目保持完整。"""
import pathlib
import shutil
import subprocess
import sys
import tempfile


def build(derived: str) -> None:
    source = pathlib.Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="obi-widget-") as scratch:
        root = pathlib.Path(scratch)
        for directory in ["Obi", "Config", "ObiKit", "ObiTests", "Widget", "Share", "Shared", "Live"]:
            (root / directory).symlink_to(source / directory, target_is_directory=True)
        project = root / "Obi.xcodeproj"
        shutil.copytree(source / project.name, project, ignore=shutil.ignore_patterns("xcuserdata"))
        graph = project / "project.pbxproj"
        contents = graph.read_text()
        for key, attribute in [("AA", "files"), ("B2", "dependencies")]:
            pair = f"{attribute} = ({key}{3:022d}, {key}{4:022d}, );"
            if contents.count(pair) != 1:
                raise ValueError(f"请核对扩展的 {attribute}")
            contents = contents.replace(pair, f"{attribute} = ({key}{3:022d}, );")
        graph.write_text(contents)
        subprocess.run(["xcodebuild", "-project", str(project), "-scheme", "Obi",
                        "-configuration", "Debug", "-destination", "generic/platform=iOS",
                        "-derivedDataPath", derived, "-jobs", "4", "COMPILER_INDEX_STORE_ENABLE=NO",
                        "build"], check=True)


if __name__ == "__main__":
    build(sys.argv[1])
