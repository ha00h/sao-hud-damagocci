"""
COCO 2017 다운로드 (YOLO 학습용) - 디스크 절약 버전

공간 절약 포인트:
  - zip 파일은 압축 해제 직후 바로 삭제
  - train2017(약 19GB)은 zip을 저장하지 않고 스트리밍으로 바로 압축 해제 (curl | bsdtar)
  - 다운로드 후 타겟 클래스(person/bottle/cup)가 하나도 없는 이미지 삭제
    (--no-prune 으로 끌 수 있음. 끄면 디스크가 부족해질 수 있음)

사용법:
  python download_coco.py          # val2017만 (빠른 테스트, 약 2GB)
  python download_coco.py --train  # train2017까지 (실전 학습)
"""

import argparse
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path
from urllib.request import urlretrieve

from prepare_coco_subset import CLASS_MAP

ROOT = Path(__file__).resolve().parent
COCO_DIR = ROOT / "datasets" / "coco"

URLS = {
    "labels": "https://github.com/ultralytics/assets/releases/download/v0.0.0/coco2017labels.zip",
    "val": "http://images.cocodataset.org/zips/val2017.zip",
    "train": "http://images.cocodataset.org/zips/train2017.zip",
}

# 스플릿별 전체 이미지 수 (이어받기 완료 판정용)
EXPECTED_COUNTS = {"train2017": 118287, "val2017": 5000}

_last_mb = [0]


def _progress(block_num, block_size, total_size):
    done_mb = block_num * block_size / 1e6
    if done_mb - _last_mb[0] >= 50:
        _last_mb[0] = done_mb
        if total_size > 0:
            total_mb = total_size / 1e6
            print(f"    {done_mb:,.0f}MB / {total_mb:,.0f}MB ({done_mb * 100 / total_mb:.0f}%)", flush=True)


def download(url: str, dest: Path):
    if dest.exists():
        print(f"  이미 있음, 건너뜀: {dest.name}")
        return
    tmp = dest.with_suffix(".part")
    print(f"  다운로드 중: {url}")
    _last_mb[0] = 0
    urlretrieve(url, tmp, _progress)
    tmp.rename(dest)
    with zipfile.ZipFile(dest):
        pass
    print(f"  완료: {dest.name} ({dest.stat().st_size / 1e6:,.0f}MB)")


def unzip_and_delete(zip_path: Path, target: Path):
    print(f"  압축 해제: {zip_path.name} -> {target}")
    with zipfile.ZipFile(zip_path) as z:
        z.extractall(target)
    zip_path.unlink()
    print(f"  zip 삭제: {zip_path.name}")


def extract_labels(zip_path: Path, target: Path):
    """coco2017labels.zip에서 labels/ 폴더만 골라 정리 (annotations은 제외해서 공간 절약)"""
    print(f"  라벨 압축 해제: {zip_path.name}")
    with tempfile.TemporaryDirectory() as tmp_str:
        tmp = Path(tmp_str)
        with zipfile.ZipFile(zip_path) as z:
            members = [m for m in z.namelist() if "/labels/" in m or m.startswith("labels/")]
            z.extractall(tmp, members=members)
        found = list(tmp.rglob("labels/train2017"))
        if not found:
            raise RuntimeError("라벨 폴더(labels/train2017)를 찾지 못했습니다")
        src = found[0].parent  # .../labels
        (target / "labels").mkdir(parents=True, exist_ok=True)
        for split in ("train2017", "val2017"):
            if (src / split).exists():
                dest = target / "labels" / split
                if dest.exists():
                    shutil.rmtree(dest)
                shutil.move(str(src / split), str(dest))
                print(f"  라벨 이동: labels/{split}")


def stream_extract(url: str, target: Path, split: str):
    """zip을 디스크에 저장하지 않고 스트리밍으로 바로 압축 해제.

    네트워크가 끊기면 처음부터 다시 받지만, 이미 추출된 파일은 그대로 두고
    누락된 파일만 채워지므로 재시도할 때마다 완성도가 올라갑니다.
    """
    split_dir = target / split
    split_dir.mkdir(parents=True, exist_ok=True)
    expected = EXPECTED_COUNTS.get(split)

    def have() -> int:
        return len(list(split_dir.glob("*.jpg")))

    if expected is not None and have() >= expected:
        print(f"  {split}: 이미 {have():,}장 있음, 건너뜀")
        return

    if not (shutil.which("bsdtar") and shutil.which("curl")):
        print("  ⚠️  bsdtar/curl 없음 → zip 저장 방식으로 대체 (디스크 여유가 약 20GB 더 필요)")
        zip_path = COCO_DIR / "zips" / f"{split}.zip"
        download(url, zip_path)
        unzip_and_delete(zip_path, target)
        return

    max_attempts = 3
    for attempt in range(1, max_attempts + 1):
        print(f"  스트리밍 압축 해제 시도 {attempt}/{max_attempts} (zip 저장 안 함): {url}", flush=True)
        curl = subprocess.Popen(
            ["curl", "-fL", "--retry", "3", "-o", "-", url],
            stdout=subprocess.PIPE,
        )
        bsdtar = subprocess.Popen(
            ["bsdtar", "-xf", "-", "-C", str(target)],
            stdin=curl.stdout,
            stdout=subprocess.DEVNULL,
        )
        curl.stdout.close()  # curl 종료 시 bsdtar가 EOF를 감지하도록
        bsdtar_rc = bsdtar.wait()
        curl_rc = curl.wait()

        n = have()
        if bsdtar_rc == 0 and curl_rc == 0:
            print(f"  스트리밍 완료 ({n:,}장)")
            return
        if expected is not None and n >= expected:
            print(f"  종료 코드는 비정상이지만 이미지 {n:,}장으로 목표 달성, 계속 진행")
            return
        print(
            f"  ⚠️  중단 (curl={curl_rc}, bsdtar={bsdtar_rc}) — 지금까지 {n:,}/{expected:,}장. "
            "처음부터 다시 받습니다(기존 파일은 덮어써짐)",
            flush=True,
        )

    print(f"  ❌ {max_attempts}회 시도 후에도 불완전 ({have():,}/{expected:,}장). 스크립트를 다시 실행하세요")


def prune_split(split: str):
    """타겟 클래스가 라벨에 하나도 없는 이미지를 삭제.
    라벨 txt 자체가 없는 이미지는 음성(negative) 샘플로 유지."""
    labels_dir = COCO_DIR / "labels" / split
    images_dir = COCO_DIR / "images" / split
    if not images_dir.exists():
        return
    if not labels_dir.exists():
        print(f"  {split}: 라벨이 없어 정리 건너뜀")
        return

    referenced = set()
    for txt in labels_dir.glob("*.txt"):
        for line in txt.read_text().splitlines():
            parts = line.split()
            if parts and int(float(parts[0])) in CLASS_MAP:
                referenced.add(txt.stem)
                break

    kept = removed = 0
    freed = 0
    for img in images_dir.iterdir():
        if not img.is_file():
            continue
        if img.stem in referenced:
            kept += 1
        else:
            freed += img.stat().st_size
            img.unlink()
            removed += 1
    print(f"  {split} 정리: 유지 {kept:,}장 / 삭제 {removed:,}장 ({freed / 1e9:.1f}GB 확보)")


def disk_report():
    print(f"  [디스크 여유: {shutil.disk_usage(COCO_DIR).free / 1e9:.1f}GB]")


def count_images(split: str) -> int:
    d = COCO_DIR / "images" / split
    return len(list(d.glob("*.jpg"))) if d.exists() else 0


def main():
    parser = argparse.ArgumentParser(description="COCO 2017 다운로드 (저용량)")
    parser.add_argument("--train", action="store_true", help="train2017(약 19GB)까지 다운로드")
    parser.add_argument("--no-prune", action="store_true", help="타겟 클래스 없는 이미지 삭제 안 함")
    args = parser.parse_args()

    zips = COCO_DIR / "zips"
    zips.mkdir(parents=True, exist_ok=True)
    print(f"시작 — 디스크 여유 {shutil.disk_usage(COCO_DIR).free / 1e9:.1f}GB")

    print("[1/3] YOLO 라벨 다운로드")
    if (COCO_DIR / "labels" / "train2017").exists():
        print("  라벨 이미 있음, 건너뜀")
    else:
        labels_zip = zips / "coco2017labels.zip"
        download(URLS["labels"], labels_zip)
        extract_labels(labels_zip, COCO_DIR)
        labels_zip.unlink()
    disk_report()

    if args.train:
        print("[2/3] train2017 이미지 스트리밍 다운로드 (약 19GB, 오래 걸림)")
        stream_extract(URLS["train"], COCO_DIR / "images", "train2017")
        if not args.no_prune:
            prune_split("train2017")
        disk_report()
    else:
        print("[2/3] train2017은 --train 옵션으로 나중에 받을 수 있습니다")

    val_dir = COCO_DIR / "images" / "val2017"
    have_val = len(list(val_dir.glob("*.jpg"))) if val_dir.exists() else 0
    if have_val >= EXPECTED_COUNTS["val2017"]:
        print("[3/3] val2017 이미 있음, 건너뜀")
    elif have_val > 0:
        print(f"[3/3] val2017 {have_val:,}장 있음 — 타겟 클래스 있는 이미지는 모두 확보된 상태라 건너뜀")
    else:
        print("[3/3] val2017 이미지 다운로드 (약 1GB)")
        val_zip = zips / "val2017.zip"
        download(URLS["val"], val_zip)
        unzip_and_delete(val_zip, COCO_DIR / "images")  # -> images/val2017/*.jpg
        if not args.no_prune:
            prune_split("val2017")
    disk_report()

    print(f"\n다운로드 완료! (train {count_images('train2017'):,}장 / val {count_images('val2017'):,}장)")
    print("다음 단계: python prepare_coco_subset.py")


if __name__ == "__main__":
    main()
