"""Screenshot every route at desktop, tablet and mobile; report browser errors."""
import pathlib, sys
from playwright.sync_api import sync_playwright

BASE = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:5599'
OUT = pathlib.Path(__file__).parent / 'shots'
ROUTES = ('dashboard activities calendar emails notifications accounts contacts leads opportunities pipeline tasks meetings calls '
          'cases documents articles campaigns targetLists massEmails emailTemplates reports users admin teams roles permissions portals '
          'authLog customFields pipeline-stages assignmentRules workflows performance forecast team reminders leadSources segments serviceRequests interactions serviceFollowUps funnel revenue people sourceReport lostDeals acquisition  pdfTemplates emailAccounts leadCapture webhooks settings integrations currencies calendars jobs '
          'accounts/accounts-1 leads/leads-1 opportunities/opportunities-1 cases/cases-1 campaigns/campaigns-1').split()
SIZES = {'desktop': (1440, 900), 'tablet': (820, 1180), 'mobile': (390, 844)}

OUT.mkdir(exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch()
    for name, (w, h) in SIZES.items():
        page = browser.new_page(viewport={'width': w, 'height': h})
        errors = []
        page.on('console', lambda m: errors.append(m.text) if m.type in ('error', 'warning') else None)
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.goto(BASE)
        page.get_by_text('Open deals').first.wait_for(timeout=30000)
        for route in ROUTES:
            before = len(errors)
            page.evaluate(f"location.hash = '/{route}'")
            page.wait_for_timeout(700)
            page.screenshot(path=OUT / f"{name}-{route.replace('/', '_')}.png")
            for e in errors[before:]:
                print(name, route, e[:300])
        page.close()
    browser.close()
print('done', len(list(OUT.glob('*.png'))), 'screenshots')
