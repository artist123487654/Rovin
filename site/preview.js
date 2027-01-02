const bar = document.querySelector('.views');
const shot = document.querySelector('#shot');
const full = document.querySelector('#full');
bar.hidden = false;
for (const button of bar.children) {
  button.addEventListener('click', () => {
    for (const tab of bar.children) tab.setAttribute('aria-pressed', String(tab === button));
    shot.alt = button.textContent.trim();
    shot.src = full.href = button.dataset.image;
  });
}
