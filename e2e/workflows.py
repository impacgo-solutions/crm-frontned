"""Drive the main workflows through the accessibility tree."""
import pathlib, re, sys, traceback
from playwright.sync_api import sync_playwright, expect

BASE = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:5599'
OUT = pathlib.Path(__file__).parent / 'shots'
results, errors = [], []


def text(page, s):
    pat = re.compile(re.escape(s))
    loc = page.get_by_text(pat).or_(page.get_by_label(pat)).or_(page.get_by_role('group', name=pat))
    expect(loc.first).to_be_attached(timeout=6000)


def button(page, name, exact=True):
    page.get_by_role('button', name=name, exact=exact).first.click()
    page.wait_for_timeout(500)


def fill(page, label, value):
    box = page.get_by_role('textbox', name=label).first
    box.click()
    page.wait_for_timeout(150)
    page.keyboard.press('Control+A')
    page.keyboard.type(value)
    page.wait_for_timeout(350)


def go(page, route):
    page.evaluate(f"location.hash = '/{route}'")
    page.wait_for_timeout(800)


def validation(page):
    go(page, 'leads')
    button(page, 'New Lead')
    button(page, 'Save Lead')
    text(page, 'Name is required')
    page.screenshot(path=OUT / 'flow-validation.png')


def create_lead(page):
    # Status starts as New and the owner as me: only the essentials are asked for.
    fill(page, 'Name *', 'Zara Testlead')
    fill(page, 'Company', 'Testlead Labs')
    fill(page, 'Email', 'zara@testlead.example')
    button(page, 'Save Lead')
    text(page, 'Lead created')


def search(page):
    go(page, 'leads')
    fill(page, 'Search leads', 'Zara Testlead')
    text(page, '1 of 35 records')


def convert(page):
    page.get_by_text('Zara Testlead').or_(page.get_by_role('group', name=re.compile('Zara Testlead'))).first.click()
    page.wait_for_timeout(700)
    button(page, 'Convert')
    text(page, 'Convert will')
    button(page, 'Convert lead')
    text(page, 'Lead converted')
    text(page, 'Testlead Labs - New deal')
    text(page, 'Customer Journey')
    page.screenshot(path=OUT / 'flow-converted.png')


def edit_and_note(page):
    button(page, 'Edit')
    fill(page, 'Amount *', '750000')
    button(page, 'Save Deal')
    text(page, 'Deal updated')
    text(page, '7,50,000')
    fill(page, 'Write a note for your team', 'Called the buyer')
    button(page, 'Post note')
    text(page, 'Note posted')


def delete(page):
    button(page, 'More actions')
    page.get_by_role('menuitem', name='Delete').click()
    page.get_by_role('button', name='Delete', exact=True).last.click()
    text(page, 'Deleted')


def pagination(page):
    go(page, 'contacts')
    text(page, 'Page 1 of 3')
    button(page, 'Next page')
    text(page, 'Page 2 of 3')


def filtering(page):
    go(page, 'cases')
    page.get_by_role('button', name=re.compile('Priority')).first.click()
    page.wait_for_timeout(400)
    page.get_by_role('menuitem', name='Urgent').click()
    page.wait_for_timeout(500)
    text(page, 'Clear filters')
    button(page, 'Clear filters')
    text(page, '24 of 24 records')


def board_move(page):
    go(page, 'pipeline')
    page.get_by_role('button', name=re.compile('^Move ')).first.click()
    page.wait_for_timeout(400)
    page.get_by_role('menuitem', name='Negotiation').click()
    text(page, 'what happens next?')
    fill(page, 'Next step', 'Send the contract')
    button(page, 'Save next step')
    text(page, 'Moved to Negotiation')


def email(page):
    go(page, 'emails')
    button(page, 'Compose')
    button(page, 'Send')
    text(page, 'Enter a recipient email')
    fill(page, 'To *', 'buyer@testlead.example')
    fill(page, 'Subject *', 'Hello there')
    button(page, 'Send')
    text(page, 'Email sent')


def stage(page):
    go(page, 'pipeline-stages')
    button(page, 'New Stage')
    fill(page, 'Stage name *', 'Pilot')
    button(page, 'Save stage')
    text(page, 'Stage saved')
    text(page, 'Pilot')


def custom_field(page):
    # An empty custom field is hidden on the record until "Show all fields".
    go(page, 'customFields')
    text(page, 'GST number')
    go(page, 'accounts/accounts-1')
    button(page, 'Show all fields', exact=False)
    text(page, 'GST number')


def settings(page):
    go(page, 'settings')
    button(page, 'Save changes')
    text(page, 'Settings saved')


def admin_tabs(page):
    # Administration is one page with a tab strip (as in HRMS); every admin screen is a tab, shown in place.
    go(page, 'admin')
    text(page, 'Users, roles and permissions')
    for label, route, shows in [('Pipeline Stages', 'pipeline-stages', 'New Stage'), ('Roles', 'roles', 'New Role'), ('Permissions', 'permissions', 'Save permissions'),
                                ('Users', 'users', 'New User')]:
        page.get_by_role('button', name=label, exact=True).first.click()
        page.wait_for_timeout(700)
        assert page.url.endswith('#/admin/' + route), (label, page.url)
        text(page, shows)
    # The tab is part of the address, so browser Back returns to it. (No reload: the demo data lives in memory.)
    go(page, 'dashboard')
    page.go_back()
    page.wait_for_timeout(800)
    assert page.url.endswith('#/admin/users'), page.url
    text(page, 'New User')
    # An old address still opens its tab.
    go(page, 'settings')
    text(page, 'General Settings')
    text(page, 'Pipeline Stages')
    page.screenshot(path=OUT / 'flow-admin-tabs.png')


def nested_pages(page):
    # A record, a "new" form or a company view shows without the sidebar, with Back to its list in the top bar.
    log_out = page.get_by_role('button', name='Log Out')
    for route, back, lands in [('leads/leads-3', 'Back to Leads', 'leads'), ('opportunities/opportunities-2', 'Back to Deals', 'pipeline'),
                               ('accounts/accounts-1', 'Back to Companies', 'accounts'), ('users/users-2', 'Back to Users', 'admin/users')]:
        go(page, route)
        expect(log_out).to_have_count(0, timeout=4000)
        button(page, back)
        assert page.url.endswith('#/' + lands), (route, page.url)
        expect(log_out.first).to_be_attached(timeout=4000)
    # A deleted record says so once, with the same Back link.
    go(page, 'leads/no-such-lead')
    text(page, 'Record not found')
    expect(page.get_by_role('button', name='Back to Leads')).to_have_count(1)
    # "new/leads" is a form over the list: the sidebar stays, and leaving by a link goes where the link points.
    go(page, 'new/leads')
    text(page, 'Save Lead')
    page.screenshot(path=OUT / 'flow-new-over-list.png')
    go(page, 'dashboard')
    page.wait_for_timeout(600)
    assert page.url.endswith('#/dashboard'), page.url
    go(page, 'leads/leads-3')
    page.screenshot(path=OUT / 'flow-nested.png')


def simple_ux(page):
    # Home starts with what to do; the charts wait under one button.
    go(page, 'dashboard')
    text(page, 'My Day')
    # HRMS-style Home: greeting card, figures, My Day beside the target, two charts and Quick Access; the rest under More.
    text(page, 'Pipeline by Stage')
    text(page, 'Quick Access')
    expect(page.get_by_text('Leads by Source')).to_have_count(0)
    button(page, re.compile(r'^More charts and lists'))
    text(page, 'Leads by Source')
    button(page, 'Hide more charts and lists')
    expect(page.get_by_text('Leads by Source')).to_have_count(0)
    # One overdue count: the My work badge, its Overdue filter and Home (on Mine) agree.
    go(page, 'activities')
    page.wait_for_timeout(800)
    n = page.evaluate(r"""() => { for (const e of document.querySelectorAll('flt-semantics')) {
        const m = ((e.getAttribute('aria-label') || '') + ' ' + e.textContent).match(/Overdue \((\d+)\)/); if (m) return m[1]; } }""")
    assert n is not None, 'no Overdue filter'
    go(page, 'dashboard')
    button(page, 'Mine')
    page.wait_for_timeout(600)
    card = page.get_by_text('Overdue Work').first.inner_text()
    assert re.search(rf'Overdue Work\s+{n}\s', card), f'Home says {card!r}, My work says {n}'
    button(page, 'Team')
    # Customer Service has three tabs; the old addresses still open.
    go(page, 'cases')
    text(page, 'Service Desk')
    expect(page.get_by_role('tab', name='Service requests')).to_have_count(0)
    expect(page.get_by_text('Service requests', exact=True)).to_have_count(0)
    go(page, 'serviceRequests')
    text(page, 'Service Requests')
    # Automation is one tab with a line on when to use each part.
    go(page, 'admin/assignmentRules')
    text(page, 'Who gets each new lead or case')
    page.get_by_role('checkbox', name='Workflows', exact=True).first.click()
    page.wait_for_timeout(700)
    expect(page).to_have_url(re.compile('#/admin/workflows$'))
    text(page, 'When something changes, do something')
    # Labelled actions on a record, plain status words, Companies.
    go(page, 'leads/leads-1')
    for name in ('Call', 'Email', 'Follow up'):
        expect(page.get_by_role('button', name=name, exact=True).first).to_be_visible()
    expect(page.get_by_role('checkbox', name='Not a fit', exact=True).first).to_be_attached()
    expect(page.get_by_role('checkbox', name='Unqualified', exact=True)).to_have_count(0)
    go(page, 'accounts')
    text(page, 'Companies')
    page.screenshot(path=OUT / 'new-simple.png')


def sales_targets(page):
    # Managers set monthly targets per person; Home shows how far along they are.
    go(page, 'people')
    text(page, 'Salespeople and Targets')
    button(page, 'Edit targets for Diya Patel')
    fill(page, 'Revenue won per month (₹) *', '500000')
    fill(page, 'Calls and meetings per month *', '12')
    button(page, 'Save targets')
    text(page, 'Targets saved for Diya Patel')
    text(page, 'calls and meetings 3 of 12')
    button(page, 'Quarter')
    text(page, 'won this quarter')
    button(page, 'Month')
    go(page, 'dashboard')
    text(page, 'Team Target — This Month')
    page.screenshot(path=OUT / 'new-targets.png')


def case_sla(page):
    # Every open case shows its clock; replying is the first response, closing asks for the resolution and a survey.
    go(page, 'serviceDesk')
    text(page, 'Pick These Up First')
    text(page, 'SLA Met')
    go(page, 'cases/cases-6')
    text(page, 'Service Level')
    text(page, 'Normal: reply within 4h')
    button(page, 'Reply to customer')
    text(page, 'Compose email')
    button(page, 'Send')
    text(page, 'Email sent')
    expect(page.get_by_text(re.compile('First response (met|missed)')).first).to_be_attached(timeout=6000)
    page.get_by_role('checkbox', name='Closed', exact=True).first.click()
    page.wait_for_timeout(500)
    text(page, 'How was it resolved?')
    fill(page, 'How was it resolved?', 'Sped up the export job')
    button(page, 'Close case')
    text(page, 'Case closed')
    text(page, 'Resolution met')
    page.screenshot(path=OUT / 'new-case-sla.png')


def sequences(page):
    # Start a follow-up plan from a lead, do a step, then they reply and it stops.
    go(page, 'leads/leads-3')
    button(page, 'Start sequence')
    page.get_by_role('button', name=re.compile('^New lead follow-up')).first.click()
    page.wait_for_timeout(700)
    text(page, 'Started "New lead follow-up"')
    text(page, 'step 1 of 5')
    button(page, 'Mark step done')
    text(page, 'Next step: WhatsApp')
    text(page, 'step 2 of 5')
    page.screenshot(path=OUT / 'new-sequence.png')
    button(page, 'They replied')
    text(page, 'Sequence stopped: they replied')
    text(page, 'stopped (Replied)')
    text(page, 'The "New lead follow-up" sequence stopped')
    # A manager builds a new plan in Administration.
    go(page, 'admin/sequences')
    button(page, 'New sequence')
    expect(page.get_by_role('button', name='Save sequence')).to_be_visible(timeout=6000)
    page.wait_for_timeout(400)
    fill(page, 'Name *', 'Expo visitors')
    fill(page, 'What to do *', 'Thank them for visiting')
    button(page, 'Add step')
    page.get_by_role('textbox', name='What to do *').last.click()
    page.keyboard.type('Send the price list')
    page.wait_for_timeout(300)
    button(page, 'Save sequence')
    text(page, 'Sequence saved')
    text(page, 'Expo visitors')
    text(page, 'Day 2 · Email')


def activities(page):
    go(page, 'activities')
    text(page, 'My work')
    button(page, 'Mark done')
    pat = re.compile('Task completed|Marked as held')
    expect(page.get_by_text(pat).or_(page.get_by_label(pat)).first).to_be_attached(timeout=6000)


def reports(page):
    go(page, 'reports')
    with page.expect_download() as d:
        button(page, 'Export CSV')
    assert d.value.suggested_filename.endswith('.csv')


def report_gallery(page):
    # HRMS-style Reports & Analytics: gallery -> Generate -> filters, compare, drill-down, export.
    go(page, 'report')
    text(page, 'Reports & Analytics')
    text(page, 'Case & SLA Report')
    page.get_by_role('button', name='Open Sales Pipeline Report').first.click()
    page.wait_for_timeout(900)
    assert page.url.endswith('#/report/pipeline'), page.url
    text(page, 'Value by Stage')
    page.get_by_role('checkbox', name='Compare to previous period').click()
    page.wait_for_timeout(500)
    text(page, 'Prev:')
    page.get_by_role('progressbar', name=re.compile('^Negotiation')).first.click()
    page.wait_for_timeout(500)
    text(page, 'Stage: Negotiation')
    with page.expect_download() as d:
        button(page, 'Export CSV')
    assert d.value.suggested_filename == 'pipeline_report.csv', d.value.suggested_filename
    page.screenshot(path=OUT / 'flow-report.png', full_page=True)
    go(page, 'report/activities')
    text(page, 'Activities by Salesperson')


def crm_basics(page):
    # Discount approval: a manager approves the salesperson's waiting request.
    go(page, 'approvals')
    text(page, 'Waiting for a Decision')
    page.get_by_role('button', name='Approve', exact=True).first.click()
    page.wait_for_timeout(500)
    page.get_by_role('button', name='Approve', exact=True).last.click()
    text(page, 'can send the quotation now')
    # Products on a deal: the amount follows the lines, and the quotation is ready to print.
    go(page, 'opportunities/opportunities-2')
    text(page, 'Products and Quotation')
    text(page, 'discount approved by')
    button(page, 'Add product')
    page.get_by_role('button', name='Product *').click()
    page.wait_for_timeout(500)
    page.get_by_role('menuitem', name=re.compile('^Online training')).click()
    page.wait_for_timeout(400)
    fill(page, 'Quantity *', '4')
    page.get_by_role('button', name='Add', exact=True).click()
    text(page, 'Online training added')
    text(page, 'Deal amount is now')
    button(page, 'Preview quotation')
    text(page, 'QUOTATION')
    button(page, 'Close')
    page.screenshot(path=OUT / 'flow-products.png', full_page=True)
    # A salesperson raises a discount above the limit: the quotation waits for a manager.
    pick_role(page, 'Sales Executive')
    go(page, 'opportunities/opportunities-2')
    page.get_by_role('button', name='Edit Online training').click()
    page.wait_for_timeout(500)
    fill(page, 'Discount', '25')
    page.get_by_role('button', name='Save', exact=True).last.click()
    text(page, 'above the 10% limit')
    button(page, 'Ask for approval')
    fill(page, 'Why is this discount needed? *', 'Customer is comparing with a competitor')
    button(page, 'Send request')
    text(page, 'Request sent to')
    text(page, 'The quotation waits for the discount approval')
    pick_role(page, 'Sales Manager')
    # The Audit Log has the approval and the product change, with who made them.
    go(page, 'admin/auditLog')
    text(page, 'Status: Pending → Approved')
    text(page, 'Products:')
    # A deleted record waits in the Recycle Bin and comes back.
    go(page, 'products/products-12')
    menu(page, 'Delete')
    page.get_by_role('button', name='Delete', exact=True).last.click()
    page.wait_for_timeout(600)
    go(page, 'admin/recycleBin')
    text(page, 'Legacy desktop licence')
    button(page, 'Restore')
    text(page, 'restored')
    # Reports: products sold, and a schedule.
    go(page, 'report/productSales')
    text(page, 'Revenue by Product')
    button(page, 'Schedule')
    page.get_by_role('button', name='Schedule', exact=True).last.click()
    text(page, 'Scheduled:')
    go(page, 'report')
    text(page, 'Scheduled Reports')
    # Territories and a person's own data.
    go(page, 'admin/territories')
    text(page, 'South India')
    go(page, 'contacts/contacts-1')
    with page.expect_download() as d:
        menu(page, 'Download personal data')
    assert d.value.suggested_filename.startswith('personal_data_'), d.value.suggested_filename


def global_search(page):
    go(page, 'dashboard')
    page.mouse.click(450, 30)  # search box; a plain pointer click, as a user does
    page.wait_for_timeout(500)
    page.keyboard.type('Northwind')
    page.wait_for_timeout(700)
    page.screenshot(path=OUT / 'flow-search.png')
    text(page, 'Northwind Traders')
    page.keyboard.press('Escape')
    page.wait_for_timeout(600)
    expect(page.get_by_role('button', name='Back', exact=True)).to_have_count(0)
    page.keyboard.press('Control+K')
    page.wait_for_timeout(600)
    button(page, 'Back')
    page.wait_for_timeout(500)


def theme(page):
    button(page, 'Toggle theme')
    page.wait_for_timeout(600)
    page.screenshot(path=OUT / 'flow-dark.png')


def mobile_nav(page):
    page.set_viewport_size({'width': 390, 'height': 844})
    go(page, 'dashboard')
    button(page, 'Menu')
    page.screenshot(path=OUT / 'flow-drawer.png')
    page.get_by_role('button', name='Customers').or_(page.get_by_text('Customers', exact=True)).first.click()
    page.wait_for_timeout(700)
    assert page.url.endswith('#/accounts'), page.url


def browser_back(page):
    go(page, 'leads')
    go(page, 'cases')
    page.go_back()
    page.wait_for_timeout(700)
    assert page.url.endswith('#/leads'), page.url
    text(page, 'Leads')


def journey(page):
    button(page, 'Create quotation')
    text(page, 'Quotation created')
    button(page, 'Convert to sales order')
    text(page, 'Sales order created')
    button(page, 'Request invoice')
    text(page, 'Invoice raised')
    button(page, 'Simulate payment')
    text(page, 'Receipt recorded')
    text(page, 'History')
    page.screenshot(path=OUT / 'flow-journey.png', full_page=True)


def drag_drop(page):
    go(page, 'pipeline')
    handle = page.get_by_role('button', name=re.compile('^Move ')).first
    name = handle.get_attribute('aria-label') or handle.inner_text()
    box = handle.bounding_box()
    x, y = box['x'] - 150, box['y'] + 30
    page.mouse.move(x, y)
    page.mouse.down()
    for i in range(1, 21):
        page.mouse.move(x + i * 28, y)
        page.wait_for_timeout(20)
    page.mouse.up()
    text(page, 'what happens next?')
    button(page, 'Skip')
    text(page, 'Moved to')
    page.screenshot(path=OUT / 'flow-drag.png')


def lost_reason(page):
    go(page, 'pipeline')
    page.get_by_role('button', name=re.compile('^Move ')).first.click()
    page.wait_for_timeout(400)
    page.get_by_role('menuitem', name='Lost').click()
    text(page, 'Why was this deal lost?')
    page.get_by_text('Competitor', exact=True).or_(page.get_by_role('button', name='Competitor')).last.click()
    text(page, 'Moved to Lost')


def account_360(page):
    go(page, 'accounts/accounts-1')
    for tab in ['Timeline', 'Sales', 'Activities', 'Service', 'Documents', 'ERP', 'Overview']:
        page.get_by_role('checkbox', name=tab, exact=True).or_(page.get_by_role('button', name=tab, exact=True)).last.click()
        page.wait_for_timeout(600)
        page.screenshot(path=OUT / f'360-{tab}.png')
    text(page, 'Details')


def saved_view(page):
    go(page, 'contacts')
    fill(page, 'Search contacts', 'a')
    button(page, 'Save view')
    fill(page, 'View name', 'My A list')
    button(page, 'Save')
    text(page, 'View saved')
    text(page, 'My A list')


def reminder(page):
    go(page, 'leads/leads-1')
    button(page, 'Follow up')
    button(page, 'OK')
    text(page, 'Reminder set')
    # The reminder is linked to the lead, so it shows on the lead and in My work.
    text(page, 'Tasks (1)')
    # The lead is Kabir's, so the reminder is in his list: a manager sees it under Team.
    go(page, 'reminders')
    button(page, 'Team')
    text(page, 'Team Work')
    text(page, 'Follow up:')


def quick_add(page):
    # A phone number alone is enough for a lead; with neither phone nor email the form says so.
    go(page, 'leads')
    button(page, 'New Lead')
    text(page, 'More details')
    fill(page, 'Name *', 'Quick Person')
    button(page, 'Save Lead')
    text(page, 'Enter a phone number or an email')
    fill(page, 'Phone', '+91 98111 22334')
    button(page, 'Save Lead')
    text(page, 'Lead created')


def tabs(page):
    go(page, 'campaigns')
    for label, route in [('Lead sources', 'leadSources'), ('Segments', 'segments'), ('Mass email', 'massEmails')]:
        page.get_by_text(label, exact=True).or_(page.get_by_role('button', name=label)).first.click()
        page.wait_for_timeout(700)
        assert page.url.endswith('#/' + route), page.url


def sidebar(page):
    for label, route in [('Leads', 'leads'), ('Deals', 'pipeline'), ('Customers', 'accounts'), ('My work', 'activities'), ('Reports', 'report'),
                         ('Campaigns', 'campaigns'), ('Customer Service', 'cases'), ('Administration', 'admin'), ('Home', 'dashboard')]:
        page.get_by_role('button', name=re.compile('^' + re.escape(label))).first.click()
        page.wait_for_timeout(600)
        assert page.url.endswith('#/' + route), (label, page.url)


def menu(page, item):
    button(page, 'More actions')
    page.get_by_role('menuitem', name=item).click()
    page.wait_for_timeout(700)


def attachments(page):
    go(page, 'accounts/accounts-1')
    with page.expect_file_chooser() as chooser:
        button(page, 'Attach file')
    chooser.value.set_files({'name': 'proposal.pdf', 'mimeType': 'application/pdf', 'buffer': b'x' * 2048})
    text(page, 'proposal.pdf')
    button(page, 'Share proposal.pdf with customer')
    text(page, 'shared with customer')
    page.screenshot(path=OUT / 'new-attachments.png', full_page=True)


def print_preview(page):
    menu(page, 'Print preview')
    text(page, 'IMPACGO')
    page.screenshot(path=OUT / 'new-print.png')
    button(page, 'Print')
    assert page.locator('#crm-print').count() == 1
    button(page, 'Close')


def customer_view(page):
    go(page, 'accounts')
    go(page, 'accounts/accounts-1')
    menu(page, 'Customer view')
    text(page, 'Your invoices')
    text(page, 'proposal.pdf')
    fill(page, 'What do you need help with?', 'Please resend our invoice')
    button(page, 'Send request')
    text(page, 'Request sent')
    text(page, 'Please resend our invoice')
    page.screenshot(path=OUT / 'new-customer.png')
    button(page, 'Close preview')


def pick_role(page, name):
    page.get_by_role('button', name=re.compile('Profile and role preview')).first.click()
    page.wait_for_timeout(500)
    page.get_by_role('menuitem', name=name).or_(page.get_by_role('menuitemcheckbox', name=name)).first.click()
    page.wait_for_timeout(700)


def role_demo(page):
    go(page, 'leads')
    pick_role(page, 'Read only')
    expect(page.get_by_role('button', name='New Lead', exact=True)).to_have_count(0)
    page.screenshot(path=OUT / 'new-readonly.png')
    pick_role(page, 'Support Agent')
    text(page, 'Not available for your role')
    expect(page.get_by_role('button', name=re.compile('^Campaigns'))).to_have_count(0)
    page.screenshot(path=OUT / 'new-support.png')
    pick_role(page, 'Sales Manager')
    expect(page.get_by_role('button', name='New Lead', exact=True)).to_have_count(1)


def my_day(page):
    go(page, 'dashboard')
    text(page, 'My Day')
    page.get_by_role('button', name=re.compile('^Complete ')).first.click()
    text(page, 'Task completed')
    page.screenshot(path=OUT / 'new-myday.png')


def quick_actions(page):
    go(page, 'accounts/accounts-1')
    go(page, 'dashboard')
    page.keyboard.press('Control+k')
    page.wait_for_timeout(900)
    text(page, 'Recently viewed')
    text(page, 'New lead')
    page.screenshot(path=OUT / 'new-palette.png')
    page.keyboard.press('Escape')
    page.wait_for_timeout(500)


def chip(page, label):
    page.get_by_role('checkbox', name=label, exact=True).last.click()
    page.wait_for_timeout(300)


def log_call(page):
    # One dialog right after a call: how it went, a note, when to follow up.
    go(page, 'leads/leads-2')
    button(page, 'Log call')
    chip(page, 'No answer')
    button(page, 'Save call')
    text(page, 'Call logged, reminder set for')
    page.screenshot(path=OUT / 'new-log-call.png')


def assign_rule(page):
    # A web lead goes to the "Web leads" owner (Diya Patel), not the catch-all rule.
    go(page, 'leads')
    button(page, 'New Lead')
    fill(page, 'Name *', 'Rule Webby')
    fill(page, 'Phone', '90000 11122')
    page.get_by_role('button', name=re.compile('Source')).first.click()
    page.wait_for_timeout(400)
    page.get_by_role('menuitem', name='Web Site').last.click()
    page.wait_for_timeout(400)
    button(page, 'Save Lead')
    text(page, 'assigned to Diya Patel')


def merge(page):
    # A second "Quick Person" with the same phone, then merged back into the first.
    go(page, 'leads')
    button(page, 'New Lead')
    fill(page, 'Name *', 'Quick Twin')
    fill(page, 'Phone', '98111 22334')
    fill(page, 'Email', 'twin@quick.example')
    button(page, 'Save Lead')
    button(page, 'Create anyway')
    text(page, 'Lead created')
    fill(page, 'Search leads', 'Quick Person')
    page.get_by_text('Quick Person').or_(page.get_by_role('group', name=re.compile('Quick Person'))).first.click()
    page.wait_for_timeout(700)
    menu(page, 'Merge a duplicate…')
    text(page, 'Likely duplicate (same phone)')
    page.screenshot(path=OUT / 'new-merge.png')
    page.get_by_role('button', name=re.compile('^Quick Twin')).first.click()
    page.wait_for_timeout(400)
    button(page, 'Merge')
    text(page, 'Merged Quick Twin into Quick Person')
    # The twin's email filled the gap on the kept lead.
    text(page, 'twin@quick.example')


def done_next(page):
    # Finishing work on an open deal asks what happens next on that deal. Earlier steps win or lose some deals, so
    # use the first one still open (its page offers "Next step").
    for n in (2, 5, 8, 11, 14, 17, 20):
        go(page, f'opportunities/opportunities-{n}')
        if page.get_by_role('button', name='Next step', exact=True).count():
            break
    button(page, 'Add task')
    fill(page, 'Subject *', 'Send pricing')
    button(page, 'Save Task')
    go(page, 'activities')
    button(page, 'Mine')
    page.wait_for_timeout(800)
    # Click the "Mark done" on the same row as the new task.
    label = page.get_by_text('Send pricing').or_(page.get_by_label(re.compile('Send pricing'))).first
    label.wait_for(timeout=6000)
    y = label.bounding_box()['y']
    done = [b for b in page.get_by_role('button', name='Mark done').all() if abs(b.bounding_box()['y'] - y) < 40]
    done[0].click()
    page.wait_for_timeout(600)
    text(page, 'What happens next on')
    fill(page, 'Next step', 'Call about pricing')
    button(page, 'Save next step')
    text(page, 'Next step saved')


def duplicate_warning(page):
    # The same phone number written differently is still caught.
    go(page, 'leads')
    button(page, 'New Lead')
    fill(page, 'Name *', 'Quick Again')
    fill(page, 'Phone', '098111-22334')
    # The hint shows while typing, before Save.
    text(page, 'It may already be in the CRM')
    button(page, 'Save Lead')
    text(page, 'Possible duplicate')
    page.screenshot(path=OUT / 'new-duplicate.png')
    button(page, 'Go back')
    # Closing a form with typed text asks first.
    button(page, 'Cancel')
    text(page, 'Discard this new lead?')
    button(page, 'Discard')
    page.wait_for_timeout(500)


def smart_paste(page):
    # A pasted email signature fills the new lead.
    go(page, 'leads')
    button(page, 'New Lead')
    button(page, 'Paste details')
    page.keyboard.type('Thanks,\nAsha Rao\nHead of Procurement\nZenith Retail Pvt Ltd\nMobile: 9876501234\nasha@zenithretail.in')
    page.wait_for_timeout(400)
    button(page, 'Fill the form')
    text(page, 'Check them, then save')
    page.screenshot(path=OUT / 'new-smart-paste.png')
    button(page, 'Save Lead')
    text(page, 'Lead created')
    fill(page, 'Search leads', 'Asha Rao')
    text(page, 'Zenith Retail Pvt Ltd')


def email_autofill(page):
    # A work email fills the company; the phone is written the standard way.
    go(page, 'leads')
    button(page, 'New Lead')
    fill(page, 'Name *', 'meena shah')
    fill(page, 'Email', 'meena@orbit-foods.in')
    fill(page, 'Phone', '09123456780')
    button(page, 'Save Lead')
    text(page, 'Lead created')
    # The search box keeps the previous step's text; clear it first.
    if page.get_by_role('button', name='Clear filters').count():
        button(page, 'Clear filters')
    fill(page, 'Search leads', 'Meena Shah')
    text(page, 'Orbit Foods')
    page.get_by_text('Meena Shah').or_(page.get_by_role('group', name=re.compile('Meena Shah'))).first.click()
    page.wait_for_timeout(700)
    text(page, '+91 91234 56780')


def app_switcher(page):
    go(page, 'dashboard')
    button(page, 'Impacgo apps')
    text(page, 'Impacgo Finance')
    page.screenshot(path=OUT / 'new-apps.png')
    page.keyboard.press('Escape')
    page.wait_for_timeout(500)


def won_guard(page):
    # A deal is won only by creating its sales order.
    go(page, 'pipeline')
    page.get_by_role('button', name=re.compile('^Move ')).first.click()
    page.wait_for_timeout(400)
    page.get_by_role('menuitem', name='Won').click()
    text(page, 'Mark this deal as won?')
    button(page, 'Create sales order')
    text(page, 'Deal marked Won')


def next_step(page):
    go(page, 'dashboard')
    page.wait_for_timeout(500)
    button(page, 'Set next step')
    # Let the dialog finish opening before typing, or the first keys can land before the field has focus. A click that
    # lands while Home is still settling is tried once more.
    save = page.get_by_role('button', name='Save next step')
    try:
        expect(save).to_be_visible(timeout=3000)
    except AssertionError:
        button(page, 'Set next step')
        expect(save).to_be_visible(timeout=6000)
    page.wait_for_timeout(400)
    fill(page, 'Next step', 'Book the demo')
    button(page, 'Save next step')
    text(page, 'Next step saved')


def work_queue(page):
    # Go through My work one item at a time: Skip, then T moves the next one to tomorrow.
    go(page, 'activities')
    page.get_by_role('button', name=re.compile('^Start queue')).first.click()
    page.wait_for_timeout(600)
    text(page, 'Work queue')
    text(page, '1 of ')
    page.screenshot(path=OUT / 'new-work-queue.png')
    button(page, 'Skip')
    text(page, '2 of ')
    page.keyboard.press('t')
    page.wait_for_timeout(600)
    text(page, 'Moved to tomorrow')
    text(page, '3 of ')
    page.get_by_role('button', name=re.compile('^Done')).first.click()
    page.wait_for_timeout(400)
    # A task on an open deal asks for the next step; skip it if it does.
    skip = page.get_by_role('button', name='Skip', exact=True)
    if page.get_by_text(re.compile('What happens next on')).count():
        skip.last.click()
        page.wait_for_timeout(400)
    text(page, '4 of ')
    button(page, 'Close queue')


def stale_stages(page):
    # Each stage has its own stale limit; changing it updates the stage list.
    go(page, 'pipeline-stages')
    text(page, 'stale after 7 days')
    button(page, 'Edit Negotiation')
    page.wait_for_timeout(400)
    fill(page, 'Stale after (days)', '30')
    page.wait_for_timeout(300)
    button(page, 'Save stage')
    page.wait_for_timeout(500)
    text(page, 'stale after 30 days')
    go(page, 'pipeline')
    text(page, 'Stale: no activity for')
    page.screenshot(path=OUT / 'new-stale-board.png')


def undo_delete(page):
    go(page, 'leads/leads-5')
    menu(page, 'Delete')
    page.get_by_role('button', name='Delete', exact=True).last.click()
    text(page, 'Deleted')
    # The newest message is the delete's (an earlier Undo may still be on screen).
    page.get_by_role('button', name='Undo', exact=True).last.click()
    page.wait_for_timeout(500)
    go(page, 'leads')
    go(page, 'leads/leads-5')
    expect(page.get_by_text('Record not found')).to_have_count(0)
    text(page, 'Details')


with sync_playwright() as p:
    page = p.chromium.launch().new_page(viewport={'width': 1440, 'height': 900})
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('console', lambda m: errors.append(m.text) if m.type == 'error' else None)
    page.goto(BASE)
    page.get_by_text('Open Deals').first.wait_for(timeout=30000)
    for step in (sidebar, validation, create_lead, search, convert, edit_and_note, journey, delete, drag_drop, lost_reason, account_360,
                 saved_view, reminder, quick_add, tabs, pagination, filtering, board_move, email,
                 stage, custom_field, settings, admin_tabs, nested_pages, simple_ux, sales_targets, case_sla, sequences, activities, reports, report_gallery, crm_basics, global_search, attachments, print_preview, customer_view, role_demo, my_day, quick_actions, log_call, assign_rule, duplicate_warning, smart_paste, email_autofill, merge, done_next, app_switcher,
                 won_guard, next_step, work_queue, stale_stages, undo_delete, theme, browser_back, mobile_nav):
        try:
            step(page)
            results.append(('PASS', step.__name__, ''))
        except Exception as e:
            page.screenshot(path=OUT / f'fail-{step.__name__}.png')
            results.append(('FAIL', step.__name__, str(e).strip().split('\n')[0][:160]))
            page.keyboard.press('Escape')
            page.wait_for_timeout(400)
            # A half-filled form asks before closing; let the next step start clean.
            if page.get_by_role('button', name='Discard', exact=True).count():
                page.get_by_role('button', name='Discard', exact=True).last.click()
                page.wait_for_timeout(400)
for r in results:
    print(*r)
print('browser errors:', len(errors), errors[:3])
