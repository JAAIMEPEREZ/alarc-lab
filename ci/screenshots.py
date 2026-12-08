"""Screenshots of the CI Jenkins build and of the page it deployed.

Reads JENKINS_USER and JENKINS_PASS from the environment and writes PNG files
to the directory given as the only argument. Expects Jenkins on 127.0.0.1:8080
and the deployed estado Service on 127.0.0.1:8081 (port-forwards).
"""
import base64
import os
import sys

from playwright.sync_api import sync_playwright

JENKINS = "http://127.0.0.1:8080"
APP = "http://127.0.0.1:8081"
JOB = f"{JENKINS}/job/alarc-lab"


def main(out):
    os.makedirs(out, exist_ok=True)
    token = base64.b64encode(f"{os.environ['JENKINS_USER']}:{os.environ['JENKINS_PASS']}".encode()).decode()
    with sync_playwright() as p:
        browser = p.chromium.launch()
        jenkins = browser.new_context(
            viewport={"width": 1280, "height": 800},
            extra_http_headers={"Authorization": f"Basic {token}"},
        )
        page = jenkins.new_page()

        def shot(name, url, full_page=False, scroll_to_end=False):
            # Jenkins pages keep polling, so wait for "load" and give scripts time to draw.
            try:
                response = page.goto(url, wait_until="load", timeout=60_000)
            except Exception as error:  # noqa: BLE001 - a missing screenshot must not fail CI
                print(f"skip {name}: {url} -> {error}")
                return False
            if response is None or not response.ok:
                print(f"skip {name}: {url} -> {response.status if response else 'no response'}")
                return False
            page.wait_for_timeout(3_000)
            if scroll_to_end:
                page.evaluate("window.scrollTo(0, document.body.scrollHeight)")
                page.wait_for_timeout(500)
            page.screenshot(path=os.path.join(out, name), full_page=full_page)
            print(f"ok   {name}: {url}")
            return True

        shot("jenkins-job.png", f"{JOB}/")
        # Stage graph from the Pipeline Graph View plugin (the URL changed between versions).
        for path in ("stages/", "pipeline-overview/", "pipeline-graph/"):
            if shot("jenkins-stages.png", f"{JOB}/1/{path}"):
                break
        shot("jenkins-console.png", f"{JOB}/1/console", scroll_to_end=True)
        jenkins.close()

        app = browser.new_context(viewport={"width": 900, "height": 320})
        page = app.new_page()
        page.goto(APP, wait_until="load", timeout=30_000)
        page.screenshot(path=os.path.join(out, "estado-page.png"))
        print("ok   estado-page.png: deployed page")
        app.close()
        browser.close()


if __name__ == "__main__":
    main(sys.argv[1])
