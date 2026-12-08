// The waitlist form, shared by the home page and the guides.
// It posts to the Sonna Golf launch list, which already takes sign-ups from the main site.
(function () {
  var ENDPOINT = "https://tyectksiawvduipblbuz.supabase.co/functions/v1/join-waitlist";
  var EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

  function joined() { document.body.classList.add("joined"); }

  document.querySelectorAll("form.waitlist").forEach(function (form) {
    var status = form.querySelector(".status");
    var button = form.querySelector("button");
    var label = button.textContent;
    form.addEventListener("submit", function (event) {
      event.preventDefault();
      var email = form.email.value.trim().toLowerCase();
      status.textContent = "";
      if (!EMAIL.test(email)) {
        status.textContent = "That does not look like an email address.";
        form.email.focus();
        return;
      }
      // A filled trap field means a script, not a person: say thanks and send nothing.
      if (form.company.value) { joined(); return; }
      button.disabled = true;
      button.textContent = "Adding you";
      fetch(ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        // The source says which page the sign-up came from.
        body: JSON.stringify({ email: email, source: form.dataset.source || "sonna-tracer", referrer: document.referrer || null })
      }).then(function (response) {
        if (!response.ok) throw new Error(String(response.status));
        joined();
      }).catch(function () {
        status.textContent = "That did not go through. Please try again.";
        button.disabled = false;
        button.textContent = label;
      });
    });
  });
})();
