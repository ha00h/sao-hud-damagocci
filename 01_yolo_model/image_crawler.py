import os
import time
import urllib.parse
import requests

# 모든 요청(검색 + 이미지 다운로드)에 공통으로 사용할 헤더
HEADERS = {
    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
}

VALID_EXT = ['jpg', 'jpeg', 'png', 'webp']

def is_valid_image(img_data, resp_headers=None):
    """실제 이미지인지 검증 (JPEG/PNG/WEBP 매직 넘버 확인)"""
    if not img_data or len(img_data) < 100:
        return False
    # JPEG: FF D8 FF
    if img_data.startswith(b'\xff\xd8\xff'):
        return True
    # PNG: 89 50 4E 47
    if img_data.startswith(b'\x89PNG'):
        return True
    # WEBP: RIFF....WEBP
    if img_data.startswith(b'RIFF') and img_data[8:12] == b'WEBP':
        return True
    # Content-Type으로도 확인
    if resp_headers is not None:
        ctype = resp_headers.get("Content-Type", "")
        if ctype.startswith("image/"):
            return True
    return False

def download_images_wikimedia(keyword, max_num=500):
    output_dir = os.path.join("dataset", keyword)
    os.makedirs(output_dir, exist_ok=True)
    print(f"\n[Wikimedia] '{keyword}' 이미지 수집 시작 (목표: {max_num}장)")

    # 다양한 연관 검색어 확장
    search_queries = [keyword]
    if " " in keyword:
        search_queries.extend(keyword.split())
    if keyword == "Coca Cola":
        search_queries.extend(["Coca-Cola can", "Coca-Cola bottle", "Coke can"])
    elif keyword == "Pepsi":
        search_queries.extend(["Pepsi can", "Pepsi bottle", "Pepsi-Cola"])
    elif keyword == "Pepero snack":
        search_queries.extend(["Pepero", "Chocolate stick snack"])

    count = 0
    failed = 0

    for q in search_queries:
        if count >= max_num:
            break

        url = f"https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch={urllib.parse.quote(q)}&gsrnamespace=6&gsrlimit=50&format=json"
        try:
            res = requests.get(url, headers=HEADERS, timeout=10).json()
            pages = res.get("query", {}).get("pages", {})

            for page_id, page_info in pages.items():
                if count >= max_num:
                    break
                title = page_info.get("title", "")
                if title:
                    image_info_url = f"https://commons.wikimedia.org/w/api.php?action=query&titles={urllib.parse.quote(title)}&prop=imageinfo&iiprop=url&format=json"
                    img_res = requests.get(image_info_url, headers=HEADERS, timeout=10).json()
                    img_pages = img_res.get("query", {}).get("pages", {})
                    for ip_id, ip_info in img_pages.items():
                        imageinfo = ip_info.get("imageinfo", [])
                        if imageinfo:
                            img_url = imageinfo[0].get("url")
                            if img_url:
                                try:
                                    # ★ 핵심 수정: 이미지 다운로드에도 User-Agent 헤더 필수!
                                    img_resp = requests.get(img_url, headers=HEADERS, timeout=10)
                                    img_data = img_resp.content

                                    # 정상 이미지인지 검증 후 저장
                                    if is_valid_image(img_data, img_resp.headers):
                                        ext = img_url.split('.')[-1].split('?')[0].lower()
                                        if ext not in VALID_EXT:
                                            ext = 'jpg'
                                        file_path = os.path.join(output_dir, f"img_{count+1:03d}.{ext}")
                                        with open(file_path, "wb") as f:
                                            f.write(img_data)
                                        count += 1
                                        print(f"다운로드 성공 ({count}/{max_num}): {img_url}")
                                    else:
                                        failed += 1
                                        print(f"건너뜀 (이미지 아님): {img_url}")
                                except Exception:
                                    continue
        except Exception as e:
            print(f"검색 오류 ({q}): {e}")

        time.sleep(1)  # Wikimedia 서버 예의상 딜레이

    print(f"[{keyword}] 수집 완료! 총 {count}장 저장됨 (건너뜀: {failed}장).")

def clean_broken_images(base_dir="dataset"):
    """에러 텍스트로 저장된 기존 이미지 파일 삭제"""
    print("\n=== 기존 깨진 이미지 정리 시작 ===")
    removed = 0
    if not os.path.exists(base_dir):
        print("dataset 폴더가 없어 정리를 건너뜁니다.")
        return
    for root, _, files in os.walk(base_dir):
        for fname in files:
            fpath = os.path.join(root, fname)
            try:
                with open(fpath, "rb") as f:
                    head = f.read(12)
                # JPEG/PNG/WEBP 매직 넘버가 아니면 삭제
                is_img = (head.startswith(b'\xff\xd8\xff') or
                          head.startswith(b'\x89PNG') or
                          (head.startswith(b'RIFF') and head[8:12] == b'WEBP'))
                if not is_img:
                    os.remove(fpath)
                    removed += 1
                    print(f"삭제됨 (깨진 파일): {fpath}")
            except Exception:
                continue
    print(f"=== 정리 완료! {removed}개 깨진 파일 삭제됨 ===\n")

def crawl_images():
    print("=== 객체 인식 학습용 데이터 크롤러 (v4 - 이미지 검증 추가) ===")

    # 시작 전 기존 깨진 파일 정리
    clean_broken_images()

    targets = {
        "코카콜라": "Coca Cola",
        "펩시": "Pepsi",
        "빼빼로(낱개)": "Pepero snack"
    }

    print("\n수집할 타겟 목록:")
    for i, name in enumerate(targets.keys(), 1):
        print(f"{i}. {name} (목표: 500장)")

    choice = input("\n원하는 타겟 번호를 입력하세요 (전체 수집하려면 엔터): ").strip()

    selected_targets = {}
    if choice == "1":
        selected_targets = {"코카콜라": targets["코카콜라"]}
    elif choice == "2":
        selected_targets = {"펩시": targets["펩시"]}
    elif choice == "3":
        selected_targets = {"빼빼로(낱개)": targets["빼빼로(낱개)"]}
    else:
        selected_targets = targets

    for item_name, query in selected_targets.items():
        download_images_wikimedia(query, max_num=500)

        # 폴더 이름 통일
        old_path = os.path.join("dataset", query)
        new_path = os.path.join("dataset", item_name)
        if os.path.exists(old_path) and old_path != new_path:
            if not os.path.exists(new_path):
                os.makedirs(new_path, exist_ok=True)
            for f in os.listdir(old_path):
                src_file = os.path.join(old_path, f)
                dst_file = os.path.join(new_path, f)
                if not os.path.exists(dst_file):
                    os.rename(src_file, dst_file)
            import shutil
            shutil.rmtree(old_path, ignore_errors=True)

    print("\n모든 크롤링 작업이 끝났습니다!")

if __name__ == "__main__":
    crawl_images()
