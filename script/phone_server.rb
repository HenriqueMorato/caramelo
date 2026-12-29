# The phone profile checks the installation without starting a listener.
failure = PhoneAccess::Preflight.failure
abort failure if failure

puts "Phone access prerequisites met. The listener is disabled."
