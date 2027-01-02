const bar = document.querySelector('.views');
const shot = document.querySelector('#shot');
const full = document.querySelector('#full');
const mobile = full.querySelector('source');
bar.hidden = false;
for (const button of bar.children) {
  button.addEventListener('click', () => {
    for (const tab of bar.children) tab.setAttribute('aria-pressed', String(tab === button));
    shot.alt = button.textContent.trim();
    if (mobile) mobile.srcset = button.dataset.image.replace('.png', '.webp');
    shot.src = full.href = button.dataset.image;
  });
}
