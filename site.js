(() => {
  const header = document.querySelector('header');
  const menu = header.querySelector('.menu');
  const nav = header.querySelector('#links');
  function toggle(open) {
    nav.classList.toggle('open', open);
    menu.setAttribute('aria-expanded', String(open));
    menu.setAttribute('aria-label', open ? 'Close menu' : 'Menu');
  }
  menu.addEventListener('click', () => toggle(!nav.classList.contains('open')));
  document.addEventListener('keydown', e => {
    if (e.key === 'Escape' && nav.classList.contains('open')) {
      toggle(false);
      menu.focus();
    }
  });
  document.addEventListener('click', e => {
    if (!header.contains(e.target) || e.target.closest('a')) toggle(false);
  });
  document.addEventListener('focusin', e => {
    if (!nav.contains(e.target) && !menu.contains(e.target)) toggle(false);
  });
  window.addEventListener('pageshow', () => toggle(false));
  matchMedia('(max-width:960px)').addEventListener('change', () => toggle(false));
  const calendar = document.querySelector('#calendar details');
  function openCalendar() {
    if (calendar && location.hash === '#calendar') calendar.open = true;
  }
  openCalendar();
  window.addEventListener('hashchange', openCalendar);
  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver(entries => entries.forEach(entry => {
      if (entry.isIntersecting) {
        entry.target.classList.add('show');
        observer.unobserve(entry.target);
      }
    }));
    document.querySelectorAll('#discover>*,.invitation article').forEach(el => observer.observe(el));
  }
})();
