import DockerGenerator from 'generator-jhipster/generators/docker';

export default class extends DockerGenerator {
  constructor(args, opts, features) {
    super(args, opts, { ...features, sbsBlueprint: true });
  }

  get [DockerGenerator.PREPARING]() {
    return this.asPreparingTaskGroup({
      // The stock generator writes docker/app.yml only for services named "app".
      addAppService({ application }) {
        application.dockerServices.push('app');
      },
    });
  }
}
