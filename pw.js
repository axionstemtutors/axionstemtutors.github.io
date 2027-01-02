// Adds a "Show password" tick box under every password field.
document.querySelectorAll('input[type="password"]').forEach(function (input) {
  var label = document.createElement('label'), box = document.createElement('input');
  label.className = 'check';
  box.type = 'checkbox';
  box.addEventListener('change', function () { input.type = box.checked ? 'text' : 'password'; });
  label.append(box, ' Show password');
  input.after(label);
  // Hide it again once the form is sent or cleared.
  if (input.form) ['submit', 'reset'].forEach(function (name) {
    input.form.addEventListener(name, function () { box.checked = false; input.type = 'password'; });
  });
});
