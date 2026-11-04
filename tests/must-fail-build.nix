# configurations that evaluate but must fail to build; run.sh builds each
# one's system.checks and expects a failure
{
  exposure = {
    pyria.services.chronyd.harden = true;
    pyria.services.chronyd.maxExposure = 1.0;
  };
}
